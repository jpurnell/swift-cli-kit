// TestBackend.swift
// SwiftCLIKit
// Created by Justin Purnell on 2026-04-10.

import Foundation

/// An in-memory terminal backend for headless testing.
///
/// `TestBackend` captures rendered buffers and allows injecting events
/// into the event stream without a real terminal.
///
/// ```swift
/// let backend = TestBackend(width: 80, height: 24)
/// await backend.inject(.key(.character("a")))
/// ```
public final class TestBackend: TerminalBackend, Sendable {
    private struct State: Sendable {
        var buffer: CellBuffer
        var history: [CellBuffer] = []
        var eventContinuation: AsyncStream<Event>.Continuation?
        var writtenOutput: [String] = []
        var isRawMode: Bool = false
        var isAlternateScreen: Bool = false
        var isMouseEnabled: Bool = false
        var isCursorHidden: Bool = false
        var callLog: [String] = []
        var terminalColors: TerminalColors?
        var colorContinuation: AsyncStream<TerminalColors>.Continuation?
    }

    private let state: LockedState<State>
    private let _eventStream: AsyncStream<Event>
    private let _colorChanges: AsyncStream<TerminalColors>
    /// Injected keys, for ``nextKey()``.
    private let keys = KeyQueue(capacity: Int.max)

    /// The width of the virtual terminal in columns.
    public let width: Int
    /// The height of the virtual terminal in rows.
    public let height: Int

    /// Creates a test backend with the given dimensions.
    /// - Parameters:
    ///   - width: Number of columns.
    ///   - height: Number of rows.
    public init(width: Int, height: Int) {
        self.width = width
        self.height = height
        var cont: AsyncStream<Event>.Continuation?
        self._eventStream = AsyncStream { cont = $0 }
        var colorCont: AsyncStream<TerminalColors>.Continuation?
        self._colorChanges = AsyncStream { colorCont = $0 }
        self.state = LockedState(State(
            buffer: CellBuffer(width: width, height: height),
            eventContinuation: cont,
            colorContinuation: colorCont
        ))
    }

    /// The current rendered buffer.
    public var currentBuffer: CellBuffer {
        state.withLock { $0.buffer }
    }

    /// The next injected key, waiting for one if none is pending. Each injected
    /// ``Event/key(_:)`` is delivered both here and through ``eventStream``; other events only
    /// through the stream.
    /// - Returns: The key, or `nil` after ``endInput()`` once every injected key has been read,
    ///   or when the calling task is cancelled.
    public func nextKey() async -> Key? {
        await keys.next()
    }

    /// Whether something is waiting in ``nextKey()``: a test that injects a key once the code
    /// under test is reading, rather than before, waits for this first.
    ///
    /// ```swift
    /// let backend = TestBackend(width: 20, height: 2)
    /// let reading = Task { await backend.nextKey() }
    /// while !backend.isAwaitingKey { await Task.yield() }
    /// await backend.inject(.key(.enter))
    /// _ = await reading.value   // .enter
    /// ```
    public var isAwaitingKey: Bool {
        keys.waiterCount > 0
    }

    /// Ends key input: ``nextKey()`` returns keys still pending, then `nil`. For testing what a
    /// session does when its client goes away.
    public func endInput() {
        keys.end()
    }

    /// Injects a single event into the event stream.
    /// - Parameter event: The event to inject.
    public func inject(_ event: Event) async {
        let cont = state.withLock { $0.eventContinuation }
        cont?.yield(event)
        if case .key(let key) = event { keys.push(key) }
    }

    /// Injects a sequence of events with an optional delay between each.
    /// - Parameters:
    ///   - events: The events to inject in order.
    ///   - delay: The delay between each event (default: zero).
    public func injectSequence(_ events: [Event], delay: Duration = .zero) async {
        for event in events {
            let cont = state.withLock { $0.eventContinuation }
            cont?.yield(event)
            if case .key(let key) = event { keys.push(key) }
            if delay > .zero {
                try? await Task.sleep(for: delay) // silent: best-effort delay between injected events; cancellation is acceptable
            }
        }
    }

    /// Waits for the next render cycle to complete.
    public func waitForRender() async {
        await Task.yield()
    }

    /// The async stream of events for consumption by the app runtime.
    public var eventStream: AsyncStream<Event> { _eventStream }

    /// All buffers that have been recorded with ``submitRender(_:)``, oldest first.
    public var renderHistory: [CellBuffer] {
        state.withLock { $0.history }
    }

    /// Clears the render history.
    public func clearHistory() {
        state.withLock { $0.history.removeAll() }
    }

    /// Records a rendered buffer as the current screen and appends it to ``renderHistory``.
    ///
    /// The ``App`` runtime calls this (through ``present(_:)``) for every frame it writes, so a test of an app asserts on
    /// ``currentBuffer`` and ``renderHistory``. A test that renders a frame itself can record it here too.
    ///
    /// ```swift
    /// let backend = TestBackend(width: 4, height: 1)
    /// var frame = Frame(buffer: CellBuffer(width: 4, height: 1), rect: Rect(x: 0, y: 0, width: 4, height: 1))
    /// frame.writeText("ok", x: 0, y: 0)
    /// backend.submitRender(frame.cellBuffer)
    /// ```
    /// - Parameter buf: The buffer to record.
    public func submitRender(_ buf: CellBuffer) {
        state.withLock { state in
            state.buffer = buf
            state.history.append(buf)
        }
    }

    // MARK: - TerminalBackend Conformance

    /// Enters raw mode (no-op for test backend).
    public func enableRawMode() throws {
        state.withLock { $0.isRawMode = true; $0.callLog.append("enableRawMode") }
    }

    /// Restores original terminal mode (no-op for test backend).
    public func disableRawMode() {
        state.withLock { $0.isRawMode = false; $0.callLog.append("disableRawMode") }
    }

    /// Returns `nil` immediately (use ``inject(_:)`` for event-driven testing).
    public func readKey() -> Key? { nil }

    /// Returns the configured test terminal dimensions.
    public func terminalSize() -> TerminalSize {
        TerminalSize(columns: width, rows: height)
    }

    /// Records the string for later assertion via ``allWrittenOutput``.
    /// - Parameter string: The text that would be written to a real terminal.
    public func write(_ string: String) {
        state.withLock { $0.writtenOutput.append(string) }
    }

    /// Marks the alternate screen as active (no-op for test backend).
    public func enterAlternateScreen() {
        state.withLock { $0.isAlternateScreen = true; $0.callLog.append("enterAlternateScreen") }
    }

    /// Marks the alternate screen as inactive (no-op for test backend).
    public func leaveAlternateScreen() {
        state.withLock { $0.isAlternateScreen = false; $0.callLog.append("leaveAlternateScreen") }
    }

    /// Marks mouse tracking as enabled (no-op for test backend).
    public func enableMouse() {
        state.withLock { $0.isMouseEnabled = true; $0.callLog.append("enableMouse") }
    }

    /// Marks mouse tracking as disabled (no-op for test backend).
    public func disableMouse() {
        state.withLock { $0.isMouseEnabled = false; $0.callLog.append("disableMouse") }
    }

    /// Marks the cursor as hidden (no-op for test backend).
    public func hideCursor() {
        state.withLock { $0.isCursorHidden = true; $0.callLog.append("hideCursor") }
    }

    /// Marks the cursor as visible (no-op for test backend).
    public func showCursor() {
        state.withLock { $0.isCursorHidden = false; $0.callLog.append("showCursor") }
    }

    /// Records the frame the ``App`` runtime just wrote, the same as ``submitRender(_:)``.
    public func present(_ buffer: CellBuffer) {
        submitRender(buffer)
    }

    /// The colours this backend reports at start (what ``detectTerminalColors()`` returns). `nil` by default: nothing is detected.
    public var terminalColors: TerminalColors? {
        get { state.withLock { $0.terminalColors } }
        set { state.withLock { $0.terminalColors = newValue } }
    }

    /// Reports a change in the terminal's colours, as a terminal would while the app runs.
    public func changeTerminalColors(_ colors: TerminalColors) {
        let continuation = state.withLock { $0.colorContinuation }
        continuation?.yield(colors)
    }

    /// The colours set with ``terminalColors``.
    public func detectTerminalColors() async -> TerminalColors? { terminalColors }

    /// Changes reported with ``changeTerminalColors(_:)``.
    public var terminalColorChanges: AsyncStream<TerminalColors>? { _colorChanges }

    // MARK: - Test Inspection

    /// The terminal lifecycle calls made on this backend, oldest first, by name: `enableRawMode`, `disableRawMode`,
    /// `enterAlternateScreen`, `leaveAlternateScreen`, `enableMouse`, `disableMouse`, `hideCursor`, `showCursor`. Writes and size
    /// queries are not included. A test of the ``App`` runtime asserts that the terminal is set up and restored in order.
    public var callLog: [String] {
        state.withLock { $0.callLog }
    }

    /// All strings that have been written through the ``write(_:)`` method.
    public var allWrittenOutput: [String] {
        state.withLock { $0.writtenOutput }
    }

    /// Whether raw mode is currently active.
    public var isRawMode: Bool {
        state.withLock { $0.isRawMode }
    }

    /// Whether the alternate screen buffer is active.
    public var isAlternateScreen: Bool {
        state.withLock { $0.isAlternateScreen }
    }

    /// Whether mouse tracking is enabled.
    public var isMouseEnabled: Bool {
        state.withLock { $0.isMouseEnabled }
    }

    /// Whether the cursor is hidden.
    public var isCursorHidden: Bool {
        state.withLock { $0.isCursorHidden }
    }
}
