// CustomNodeSwiftUITests.swift
// SwiftGUIKitSwiftUI
// Node.custom on the SwiftUI surface (RED first). SwiftUI view trees are opaque, so these check the wiring: which path the
// renderer took, and that the app's `onAction` reaches the node.

#if canImport(SwiftUI)
import Testing
import Foundation
import SwiftUI
import SwiftCLIKit
import SwiftGUIKit
@testable import SwiftGUIKitSwiftUI

/// Records the actions a node reports, from `@Sendable` closures.
// Justification: `storage` is never touched outside `lock`, so the mutable state cannot be raced.
private final class ActionLog: @unchecked Sendable {
    private let lock = NSLock()
    private var storage: [NodeAction] = []
    var actions: [NodeAction] { lock.lock(); defer { lock.unlock() }; return storage }
    func record(_ action: NodeAction) { lock.lock(); defer { lock.unlock() }; storage.append(action) }
}

/// A node with a SwiftUI refinement. Building its view reports one action, which stands in for a tap: a test cannot tap an
/// opaque view, but it can see that the renderer built this node's own view and passed it the app's `onAction`.
private struct Native: SwiftUIRenderableNode, Equatable {
    var kind: String { "native" }
    var id: String? { "nat" }
    func fallback() -> Node { .paragraph(text: "fallback", alignment: .left, wrap: false, color: .accent) }
    func view(resolver: AppleTokenResolver, onAction: @escaping @Sendable (NodeAction) -> Void) -> AnyView {
        onAction(.custom(id: "nat", name: "built", value: nil))
        return AnyView(Text("native"))
    }
}

/// A node with only a fallback.
private struct FallbackOnly: RenderableNode, Equatable {
    var kind: String { "fallback-only" }
    func fallback() -> Node { .paragraph(text: "plain", alignment: .left, wrap: false, color: .accent) }
}

/// A terminal-only node: on the SwiftUI surface it must draw its fallback.
private struct TerminalOnly: TerminalRenderableNode {
    var kind: String { "terminal-only" }
    func fallback() -> Node { .paragraph(text: "plain", alignment: .left, wrap: false, color: .accent) }
    func measure(available: Size) -> Size { Size(width: 1, height: 1) }
    func render(into frame: inout Frame, resolver: any TokenResolver, context: DesignContext) {}
}

/// A bug: a fallback that is itself custom.
private struct Looping: RenderableNode {
    var kind: String { "looping" }
    func fallback() -> Node { .custom(Looping()) }
}

@Suite("Node.custom on the SwiftUI surface")
struct CustomNodeSwiftUITests {

    private let renderer = SwiftUIRenderer()

    @Test("a node with a SwiftUI refinement builds its own view and is handed the app's onAction")
    func nativeView() {
        let log = ActionLog()
        _ = renderer.view(for: .custom(Native()), onAction: { log.record($0) })
        #expect(log.actions == [.custom(id: "nat", name: "built", value: nil)])
    }

    @Test("a node with only a fallback builds without reporting anything")
    func fallbackOnly() {
        let log = ActionLog()
        _ = renderer.view(for: .custom(FallbackOnly()), onAction: { log.record($0) })
        #expect(log.actions.isEmpty)
    }

    @Test("a terminal-only node is drawn through its fallback here")
    func terminalOnly() {
        let log = ActionLog()
        _ = renderer.view(for: .custom(TerminalOnly()), onAction: { log.record($0) })
        #expect(log.actions.isEmpty)
    }

    @Test("a fallback that is itself custom builds an empty view and does not loop")
    func loopingFallback() {
        let log = ActionLog()
        _ = renderer.view(for: .custom(Looping()), onAction: { log.record($0) })
        #expect(log.actions.isEmpty)
    }

    #if os(macOS)
    // A stack's children are built when SwiftUI evaluates the body, not when `view(for:)` returns, so this renders the scene.
    @Test("a custom node inside a stack still reaches its own view")
    @MainActor
    func insideStack() {
        let log = ActionLog()
        let scene = Node.stack(axis: .vertical, spacing: .xs, children: [
            StackChild(.paragraph(text: "top", alignment: .left, wrap: false, color: .accent)),
            StackChild(.custom(Native())),
        ])
        let content = renderer.view(for: scene, onAction: { log.record($0) }).frame(width: 120, height: 80)
        _ = ImageRenderer(content: content).cgImage
        #expect(log.actions.contains(.custom(id: "nat", name: "built", value: nil)))
    }
    #endif
}
#endif
