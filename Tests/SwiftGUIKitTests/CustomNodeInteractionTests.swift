// CustomNodeInteractionTests.swift
// SwiftGUIKit
// Node.custom, interaction slice (RED first): an id, an action, a terminal key hook, and a lookup by id.
// There is no focus engine in SwiftGUIKit; the app owns the key loop, finds the node by id and hands it the key.

import Testing
import SwiftCLIKit
@testable import SwiftGUIKit

/// An interactive terminal node: id "tg", reacts to Enter and to a typed character.
private struct Toggle: TerminalInteractiveNode, Equatable {
    var kind: String { "toggle" }
    var id: String? { "tg" }
    func fallback() -> Node { .paragraph(text: "[ ]", alignment: .left, wrap: false, color: .accent) }
    func measure(available: Size) -> Size { Size(width: 3, height: 1) }
    func render(into frame: inout Frame, resolver: any TokenResolver, context: DesignContext) {}
    func handle(_ key: Key) -> NodeAction? {
        switch key {
        case .enter: return .custom(id: "tg", name: "pressed", value: nil)
        case .character(let c): return .custom(id: "tg", name: "typed", value: String(c))
        default: return nil
        }
    }
}

/// A node with an id that the test can vary, to check document order.
private struct Tagged: RenderableNode, Equatable {
    let tag: String
    var kind: String { tag }
    var id: String? { "dup" }
    func fallback() -> Node { .spacer }
}

/// A node with no id.
private struct Plain: RenderableNode, Equatable {
    var kind: String { "plain" }
    func fallback() -> Node { .spacer }
}

/// A node whose *fallback* holds an interactive node: the lookup walks the scene, not fallbacks.
private struct Wrapper: RenderableNode, Equatable {
    var kind: String { "wrapper" }
    func fallback() -> Node { .stack(axis: .vertical, spacing: .xs, children: [StackChild(.custom(Toggle()))]) }
}

private func nested(_ leaf: Node) -> Node {
    .block(title: nil, borders: .all, boxDrawing: .unicode, titleAlignment: .left,
           child: .padding(.s, child: .stack(axis: .vertical, spacing: .xs, children: [
               StackChild(.spacer), StackChild(leaf),
           ])))
}

@Suite("NodeAction.custom")
struct NodeActionCustomTests {

    @Test("compares by id, name and value")
    func equality() {
        #expect(NodeAction.custom(id: "a", name: "copy", value: "x") == .custom(id: "a", name: "copy", value: "x"))
        #expect(NodeAction.custom(id: "a", name: "copy", value: "x") != .custom(id: "b", name: "copy", value: "x"))
        #expect(NodeAction.custom(id: "a", name: "copy", value: "x") != .custom(id: "a", name: "paste", value: "x"))
        #expect(NodeAction.custom(id: "a", name: "copy", value: "x") != .custom(id: "a", name: "copy", value: "y"))
    }

    @Test("no value is not the same as an empty value")
    func nilVersusEmpty() {
        #expect(NodeAction.custom(id: "a", name: "copy", value: nil) != .custom(id: "a", name: "copy", value: ""))
    }

    @Test("it is not any of the existing actions")
    func distinct() {
        #expect(NodeAction.custom(id: "a", name: "selected", value: "1") != .selected(id: "a", 1))
        #expect(NodeAction.custom(id: "a", name: "submitted", value: nil) != .submitted(id: "a"))
    }
}

@Suite("Node.customNode(id:)")
struct CustomNodeLookupTests {

    @Test("finds a custom node at the root")
    func root() {
        #expect(Node.custom(Toggle()).customNode(id: "tg")?.kind == "toggle")
    }

    @Test("finds it through a block, padding and a stack")
    func nestedScene() {
        #expect(nested(.custom(Toggle())).customNode(id: "tg")?.kind == "toggle")
    }

    @Test("an unknown id finds nothing")
    func unknown() {
        #expect(nested(.custom(Toggle())).customNode(id: "nope") == nil)
        #expect(Node.spacer.customNode(id: "tg") == nil)
    }

    @Test("a node with no id is never found, whatever id is asked for")
    func noId() {
        #expect(Node.custom(Plain()).customNode(id: "") == nil)
        #expect(Node.custom(Plain()).customNode(id: "plain") == nil)
    }

    @Test("with the same id twice, the first in document order wins")
    func firstWins() {
        let scene = Node.stack(axis: .vertical, spacing: .xs, children: [
            StackChild(.custom(Tagged(tag: "first"))), StackChild(.custom(Tagged(tag: "second"))),
        ])
        #expect(scene.customNode(id: "dup")?.kind == "first")
    }

    @Test("it walks the scene, not a node's fallback")
    func notFallbacks() {
        #expect(Node.custom(Wrapper()).customNode(id: "tg") == nil)
    }

    @Test("the app hands the found node a key and gets its action")
    func handlesKeys() throws {
        let scene = nested(.custom(Toggle()))
        let found = try #require(scene.customNode(id: "tg") as? any TerminalInteractiveNode)
        #expect(found.handle(.enter) == .custom(id: "tg", name: "pressed", value: nil))
        #expect(found.handle(.character("x")) == .custom(id: "tg", name: "typed", value: "x"))
        #expect(found.handle(.escape) == nil)
    }
}
