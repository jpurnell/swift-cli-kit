// AppRuntime.swift
// SwiftCLIKit
//
// The loop behind `App.run`. One task consumes one stream of inputs, so `update` runs one message at a time with no lock and no
// actor; everything that produces input (keys, resizes, signals, commands, subscriptions) is a child task that posts to the
// stream. Design: project/plans/proposals/2026-11-26_AppRuntime.md; decisions in ADR-002.

import Foundation

/// What the loop receives.
private enum RuntimeInput<Message: Sendable>: Sendable {
    case event(Event)
    /// A message from a command or subscription; `delivered` is called when the loop takes it off the queue.
    case message(Message, delivered: (@Sendable () -> Void)?)
    case inputEnded
    case signal(SignalRequest)
}

/// How often the runtime looks for a signal, on the injected clock.
private let signalPollInterval = Duration.milliseconds(50)
/// A resize is looked for on every this-many signal polls (100 ms) when the backend has no resize stream of its own.
private let polledResizeEvery = 2

extension App {

    /// The loop, with the signal source supplied (tests give a fake; ``run(on:clock:mouse:)`` gives the OS's).
    func run(
        on backend: any TerminalBackend,
        clock: any Clock<Duration>,
        mouse: Bool = false,
        signals: any SignalSource
    ) async throws {
        let session = TerminalSession(backend: backend, mouse: mouse)
        try session.open()
        defer { session.close() }

        // The terminal's colours are learned once, now: after the terminal is set up and before anything reads the keyboard, so the
        // answer cannot be mistaken for keystrokes and the first frame can already be fitted to it.
        let detectedColors = await backend.detectTerminalColors()

        let (inputs, continuation) = AsyncStream.makeStream(of: RuntimeInput<Message>.self, bufferingPolicy: .unbounded)
        let effects = EffectRunner<Message>(clock: clock) { message, delivered in
            continuation.yield(.message(message, delivered: delivered))
        }

        // Producers: each is a child task that only posts to `inputs`.
        let keys = Task {
            while !Task.isCancelled, let key = await backend.nextKey() {
                if case .mouse(let mouseEvent) = key {
                    continuation.yield(.event(.mouse(mouseEvent)))
                } else {
                    continuation.yield(.event(.key(key)))
                }
            }
            if !Task.isCancelled { continuation.yield(.inputEnded) }
        }
        let colorChangeStream = backend.terminalColorChanges
        let colorChanges = Task {
            guard let colorChangeStream else { return }
            for await colors in colorChangeStream {
                continuation.yield(.event(.terminalColors(colors)))
            }
        }
        let resizeStream = backend.resizes
        let resizes = Task {
            guard let resizeStream else { return }
            for await size in resizeStream {
                continuation.yield(.event(.resize(width: size.columns, height: size.rows)))
            }
        }
        let erasedClock: any Clock<Duration> = clock
        let polling = pollingTask(
            clock: erasedClock, signals: signals, pollsSize: resizeStream == nil,
            initialSize: backend.terminalSize(), sizeNow: { backend.terminalSize() }, continuation: continuation)

        var model = initialModel
        var renderer = DiffRenderer()
        var previous: CellBuffer?
        var clearFirst = false

        func render() {
            let size = backend.terminalSize()
            guard size.columns > 0, size.rows > 0 else { return }
            var frame = Frame(
                buffer: CellBuffer(width: size.columns, height: size.rows),
                rect: Rect(x: 0, y: 0, width: size.columns, height: size.rows))
            view(model)(&frame)
            let current = frame.cellBuffer
            var output = renderer.render(current: current, previous: previous)
            if clearFirst {
                output = ANSICodes.clearScreen + output
                clearFirst = false
            }
            backend.write(output)
            backend.present(current)
            previous = current
        }

        /// Runs `update` for `message`, interprets what it returns, and keeps subscriptions in step. True if it asked to quit.
        func apply(_ message: Message) -> Bool {
            var quit = false
            for command in update(&model, message) where effects.run(command) { quit = true }
            effects.reconcile(subscriptions?(model) ?? [])
            return quit
        }

        /// ``apply(_:)``, then draws.
        func handle(_ message: Message) -> Bool {
            let quit = apply(message)
            render()
            return quit
        }

        /// Puts the terminal back, stops the process, and (once something continues it) sets the terminal up again and draws
        /// everything from scratch. Returns the error if raw mode cannot be entered again.
        func suspendAndResume() -> (any Error)? {
            session.suspend()
            signals.stopProcess()
            do {
                try session.resume()
            } catch {
                return error
            }
            redrawEverything()
            return nil
        }

        /// The screen may have been used, or resized, while the process was stopped: draw all of it again.
        func redrawEverything() {
            previous = nil
            clearFirst = true
            render()
        }

        var failure: (any Error)?

        // The detected colours are handled before the first frame, so that frame is already fitted to them.
        var quitAtStart = false
        if let detectedColors, let message = mapEvent?(.terminalColors(detectedColors)) {
            quitAtStart = apply(message)
        }
        render()
        effects.reconcile(subscriptions?(model) ?? [])

        loop: for await input in inputs where !quitAtStart {
            switch input {
            case .inputEnded, .signal(.quit):
                break loop
            case .signal(.suspend):
                // Ignored where nothing could resume the process (over `ssh -t host command`, say): nothing is torn down.
                if signals.canSuspend(), let error = suspendAndResume() {
                    failure = error
                    break loop
                }
            case .signal(.resume):
                redrawEverything()
            case .message(let message, let delivered):
                delivered?()
                if handle(message) { break loop }
            case .event(let event):
                var isResize = false
                if case .resize = event {
                    isResize = true
                    previous = nil
                    clearFirst = true
                }
                if let message = mapEvent?(event) {
                    if handle(message) { break loop }
                } else if case .key(.ctrlC) = event {
                    break loop
                } else if case .key(.character("\u{1A}")) = event {
                    // Ctrl-Z in raw mode is a byte (0x1A, decoded as that control character), not a signal; an app that does not
                    // map it steps aside like any other program.
                    if signals.canSuspend(), let error = suspendAndResume() {
                        failure = error
                        break loop
                    }
                } else if isResize {
                    render()
                }
            }
        }

        // Leaving: stop everything that could post, wait for the readers to finish, and let `defer` restore the terminal.
        effects.cancelAll()
        keys.cancel()
        colorChanges.cancel()
        resizes.cancel()
        polling.cancel()
        continuation.finish()
        await keys.value
        await colorChanges.value
        await resizes.value
        await polling.value
        if let failure { throw failure }
    }
}

/// Looks for a signal every 50 ms, and (when the backend has no resize stream of its own) for a resize every 100 ms, on a
/// fixed-rate schedule that starts when it is created, so what it notices does not depend on when its task first runs.
private func pollingTask<C: Clock<Duration>, Message: Sendable>(
    clock: C,
    signals: any SignalSource,
    pollsSize: Bool,
    initialSize: TerminalSize,
    sizeNow: @escaping @Sendable () -> TerminalSize,
    continuation: AsyncStream<RuntimeInput<Message>>.Continuation
) -> Task<Void, Never> {
    let first = clock.now.advanced(by: signalPollInterval)
    return Task { [first] in
        var next = first
        var lastSize = initialSize
        var polls = 0
        while !Task.isCancelled {
            do {
                try await clock.sleep(until: next, tolerance: nil)
            } catch {
                RuntimeDiagnostics.logger.debug("The runtime's polling was cancelled.")
                return
            }
            next = next.advanced(by: signalPollInterval)
            if let request = signals.poll() { continuation.yield(.signal(request)) }
            polls += 1
            if pollsSize, polls.isMultiple(of: polledResizeEvery) {
                let size = sizeNow()
                if size != lastSize {
                    lastSize = size
                    continuation.yield(.event(.resize(width: size.columns, height: size.rows)))
                }
            }
        }
    }
}
