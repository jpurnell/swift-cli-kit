// CustomNodeTests.swift
// SwiftGUIKit
// Node.custom: the extension point (RED first). Design: project/plans/proposals/2026-11-28_NodeCustom.md.

import Testing
import SwiftCLIKit
@testable import SwiftGUIKit

// MARK: - Fixtures

/// A node that stands for a paragraph on any surface: the minimum a custom node must supply.
private struct Banner: RenderableNode, Equatable {
    let text: String
    var kind: String { "banner" }
    func fallback() -> Node { .paragraph(text: text, alignment: .left, wrap: false, color: .accent) }
}

/// Same shape and content as `Banner`, different kind: must never compare equal to it.
private struct Notice: RenderableNode, Equatable {
    let text: String
    var kind: String { "notice" }
    func fallback() -> Node { .paragraph(text: text, alignment: .left, wrap: false, color: .accent) }
}

/// A node that draws itself on the terminal: a `#` in the top-left cell, three wide and two high.
private struct Probe: TerminalRenderableNode {
    var kind: String { "probe" }
    func fallback() -> Node { .spacer }
    func measure(available: Size) -> Size { Size(width: 3, height: 2) }
    func render(into frame: inout Frame, resolver: any TokenResolver, context: DesignContext) {
        frame.setCell(x: 0, y: 0, cell: Cell(character: "#"))
    }
}

/// A bug: a fallback that is itself custom. The renderer must not loop on it.
private struct Looping: RenderableNode {
    var kind: String { "looping" }
    func fallback() -> Node { .custom(Looping()) }
}

/// An interactive node: it has an id.
private struct Button: RenderableNode, Equatable {
    var kind: String { "button" }
    var id: String? { "go" }
    func fallback() -> Node { .paragraph(text: "Go", alignment: .left, wrap: false, color: .accent) }
}

private func blankFrame(width: Int, height: Int) -> Frame {
    Frame(buffer: CellBuffer(width: width, height: height), rect: Rect(x: 0, y: 0, width: width, height: height))
}

private func sameCells(_ a: Frame, _ b: Frame, width: Int, height: Int) -> Bool {
    for y in 0..<height {
        for x in 0..<width where a.cellBuffer[x, y] != b.cellBuffer[x, y] { return false }
    }
    return true
}

// MARK: - Equality

@Suite("Node.custom: equality")
struct CustomNodeEqualityTests {

    @Test("two custom nodes of the same kind and content are equal")
    func sameContent() {
        #expect(Node.custom(Banner(text: "hi")) == Node.custom(Banner(text: "hi")))
    }

    @Test("different content is not equal")
    func differentContent() {
        #expect(Node.custom(Banner(text: "hi")) != Node.custom(Banner(text: "ho")))
    }

    @Test("different kinds are not equal, even with the same content")
    func differentKind() {
        #expect(Node.custom(Banner(text: "hi")) != Node.custom(Notice(text: "hi")))
    }

    @Test("a custom node is never equal to a built-in node, including the one it falls back to")
    func notBuiltIn() {
        let banner = Banner(text: "hi")
        #expect(Node.custom(banner) != banner.fallback())
        #expect(Node.custom(banner) != Node.spacer)
    }

    @Test("a node that is not Equatable is never the same as another, so it is always redrawn")
    func notEquatable() {
        #expect(Node.custom(Probe()) != Node.custom(Probe()))
    }

    @Test("equality sees through containers: a stack holding a custom node compares by that node's content")
    func insideStack() {
        func stack(_ text: String) -> Node {
            .stack(axis: .vertical, spacing: .xs, children: [StackChild(.custom(Banner(text: text)))])
        }
        #expect(stack("a") == stack("a"))
        #expect(stack("a") != stack("b"))
    }

    @Test("the built-in cases still compare as before")
    func builtInsUnchanged() {
        #expect(Node.spacer == Node.spacer)
        #expect(Node.gauge(ratio: 0.5, label: nil, fill: .accent, track: .accent)
                == Node.gauge(ratio: 0.5, label: nil, fill: .accent, track: .accent))
        #expect(Node.gauge(ratio: 0.5, label: nil, fill: .accent, track: .accent)
                != Node.gauge(ratio: 0.6, label: nil, fill: .accent, track: .accent))
    }

    @Test("a node has no id unless it says so")
    func ids() {
        #expect(Banner(text: "x").id == nil)
        #expect(Button().id == "go")
    }
}

// MARK: - Terminal rendering

@Suite("Node.custom: terminal rendering")
struct CustomNodeRenderingTests {

    private let resolver = TerminalTokenResolver()
    private let ctx = DesignContext.terminalTruecolor
    private var renderer: CellRenderer { CellRenderer(resolver: resolver, context: ctx) }

    @Test("a node with only a fallback draws exactly what its fallback draws")
    func fallbackDraws() {
        let banner = Banner(text: "hello")
        var viaCustom = blankFrame(width: 12, height: 2)
        var viaFallback = blankFrame(width: 12, height: 2)
        renderer.render(.custom(banner), into: &viaCustom)
        renderer.render(banner.fallback(), into: &viaFallback)
        #expect(sameCells(viaCustom, viaFallback, width: 12, height: 2))
        #expect(viaCustom.cellBuffer[0, 0].character == "h")
    }

    @Test("a terminal node draws itself, not its fallback")
    func terminalNodeDraws() {
        var frame = blankFrame(width: 4, height: 2)
        renderer.render(.custom(Probe()), into: &frame)
        #expect(frame.cellBuffer[0, 0].character == "#")
    }

    @Test("a terminal node measures itself")
    func terminalNodeMeasures() {
        #expect(renderer.measure(.custom(Probe()), available: Size(width: 10, height: 10)) == Size(width: 3, height: 2))
    }

    @Test("a fallback-only node measures as its fallback does")
    func fallbackMeasures() {
        let banner = Banner(text: "hello")
        let available = Size(width: 20, height: 5)
        #expect(renderer.measure(.custom(banner), available: available) == renderer.measure(banner.fallback(), available: available))
    }

    @Test("a fallback that is itself custom draws nothing and does not loop")
    func loopingFallback() {
        var frame = blankFrame(width: 6, height: 2)
        renderer.render(.custom(Looping()), into: &frame)
        #expect(sameCells(frame, blankFrame(width: 6, height: 2), width: 6, height: 2))
        #expect(renderer.measure(.custom(Looping()), available: Size(width: 6, height: 2)) == Size(width: 0, height: 0))
    }

    @Test("a custom node inside a stack is drawn where the stack puts it")
    func insideStack() {
        let node = Node.stack(axis: .vertical, spacing: .xs, children: [
            StackChild(.paragraph(text: "top", alignment: .left, wrap: false, color: .accent), size: .fixed(1)),
            StackChild(.custom(Probe()), size: .fixed(1)),
        ])
        var frame = blankFrame(width: 6, height: 2)
        renderer.render(node, into: &frame)
        #expect(frame.cellBuffer[0, 0].character == "t")
        #expect(frame.cellBuffer[0, 1].character == "#")
    }
}
