// App.swift
// SwiftCLIKit
// Created by Justin Purnell on 2026-04-10.

import Foundation

/// The top-level Elm-architecture runtime for a terminal application.
///
/// `App` ties together model, update, view, subscriptions, and event mapping
/// into a self-contained program that drives a raw terminal session.
///
/// ```swift
/// struct MyModel: Sendable { var count = 0 }
/// enum Msg: Sendable { case quit }
///
/// let app = App<MyModel, Msg>(
///     initialModel: MyModel(),
///     update: { model, msg in
///         // handle messages, return commands
///         return [.none]
///     },
///     view: { model in { frame in
///         frame.writeText("Hello", x: 0, y: 0)
///     }},
///     mapEvent: { event in
///         if case .key(.character("q")) = event { return Msg.quit }
///         return nil
///     }
/// )
/// try await app.run()
/// ```
public struct App<Model: Sendable, Message: Sendable>: Sendable {
    let initialModel: Model
    let update: @Sendable (inout Model, Message) -> [Cmd<Message>]
    let view: @Sendable (Model) -> (inout Frame) -> Void
    let subscriptions: (@Sendable (Model) -> [Subscription<Message>])?
    let mapEvent: (@Sendable (Event) -> Message?)?

    /// Creates an app with the given Elm-architecture components.
    /// - Parameters:
    ///   - initialModel: The starting state.
    ///   - update: Processes messages and returns commands.
    ///   - view: Renders the model into a frame.
    ///   - subscriptions: Returns active subscriptions based on the model.
    ///   - mapEvent: Maps raw terminal events to application messages.
    public init(
        initialModel: Model,
        update: @Sendable @escaping (inout Model, Message) -> [Cmd<Message>],
        view: @Sendable @escaping (Model) -> (inout Frame) -> Void,
        subscriptions: (@Sendable (Model) -> [Subscription<Message>])? = nil,
        mapEvent: (@Sendable (Event) -> Message?)? = nil
    ) {
        self.initialModel = initialModel
        self.update = update
        self.view = view
        self.subscriptions = subscriptions
        self.mapEvent = mapEvent
    }

    /// Runs the app until a ``Cmd/quit`` is returned, the task is cancelled, input ends, or the OS asks it to stop.
    ///
    /// It sets the terminal up (raw mode, alternate screen, hidden cursor, and mouse tracking if `mouse` is `true`), draws the
    /// initial model, and then handles one message at a time: a key, mouse or resize event goes through `mapEvent`, a message
    /// from a ``Cmd`` or a ``Subscription`` arrives as it is, and each handled message runs `update`, interprets the commands it
    /// returns, makes the subscriptions match the new model, and draws the result. Only the cells that changed are written.
    /// **Leaving always puts the terminal back, once**: after a quit, a cancellation, the end of input, a signal, or a failure.
    ///
    /// - Ctrl-C quits, unless `mapEvent` returns a message for it.
    /// - Cancelling the task that calls `run` ends the loop and returns normally; it does not throw.
    /// - Suspending the app (SIGTSTP) is not handled.
    ///
    /// - Parameters:
    ///   - backend: Where input comes from and output goes. A real terminal by default; pass a ``TestBackend`` to test.
    ///   - clock: The only source of time for ``Cmd/delay(_:then:)``, timer subscriptions and the runtime's own polling. Pass a
    ///     ``ManualClock`` to test without waiting.
    ///   - mouse: Whether to turn mouse tracking on.
    /// - Throws: The error from entering raw mode, if the terminal cannot be set up; nothing else is done in that case.
    public func run(
        on backend: any TerminalBackend = RealBackend(detectsTerminalColors: true),
        clock: any Clock<Duration> = ContinuousClock(),
        mouse: Bool = false
    ) async throws {
        let signals = OSSignals()
        defer { signals.close() }
        try await run(on: backend, clock: clock, mouse: mouse, signals: signals)
    }
}
