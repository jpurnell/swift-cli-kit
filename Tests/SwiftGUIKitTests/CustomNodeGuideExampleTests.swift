// CustomNodeGuideExampleTests.swift
// SwiftGUIKit
// The worked example in Documentation/SwiftGUIKit.md ("Adding a node of your own"), kept here so the guide shows code that compiles
// and behaves as its prose says. If this file changes, change the guide to match.

import Testing
import SwiftCLIKit
@testable import SwiftGUIKit

/// A short label in brackets, such as `[OK]`, that reacts to Enter. (Identical to the guide's `Badge`.)
private struct Badge: TerminalInteractiveNode, Equatable {
    let text: String

    var kind: String { "badge" }
    var id: String? { "badge" }          // interactive: the app finds it by this

    // Required: what every surface draws if it has nothing better.
    func fallback() -> Node {
        .paragraph(text: "[\(text)]", alignment: .left, wrap: false, color: .accent)
    }

    // Optional, for the terminal: size and draw it yourself.
    func measure(available: Size) -> Size { Size(width: min(text.count + 2, available.width), height: 1) }
    func render(into frame: inout Frame, resolver: any TokenResolver, context: DesignContext) {
        let accent = resolver.color(.accent, in: context)
        frame.writeText("[\(text)]", x: 0, y: 0, fg: accent.color, attributes: accent.attributes)
    }

    // Optional, for the terminal: react to a key.
    func handle(_ key: Key) -> NodeAction? {
        key == .enter ? .custom(id: "badge", name: "pressed", value: text) : nil
    }
}

@Suite("The guide's Badge example")
struct CustomNodeGuideExampleTests {

    private let scene = Node.stack(axis: .vertical, spacing: .xs, children: [
        StackChild(.custom(Badge(text: "OK")), size: .fixed(1)),
    ])
    private var renderer: CellRenderer { CellRenderer(resolver: TerminalTokenResolver(), context: .terminalTruecolor) }

    private func row(of frame: Frame, width: Int) -> String {
        String((0..<width).map { frame.cellBuffer[$0, 0].character })
    }

    @Test("it draws itself as [OK] on the terminal")
    func drawsBrackets() {
        var frame = Frame(buffer: CellBuffer(width: 8, height: 1), rect: Rect(x: 0, y: 0, width: 8, height: 1))
        renderer.render(scene, into: &frame)
        #expect(row(of: frame, width: 8) == "[OK]    ")
    }

    @Test("its fallback is the same text as a paragraph, which is what other surfaces draw")
    func fallbackText() {
        #expect(Badge(text: "OK").fallback() == .paragraph(text: "[OK]", alignment: .left, wrap: false, color: .accent))
    }

    @Test("it measures to its text plus two brackets, and no wider than the space")
    func measures() {
        #expect(renderer.measure(.custom(Badge(text: "OK")), available: Size(width: 20, height: 3)) == Size(width: 4, height: 1))
        #expect(renderer.measure(.custom(Badge(text: "OK")), available: Size(width: 3, height: 3)) == Size(width: 3, height: 1))
    }

    @Test("the app finds it by id and Enter gives the action the guide shows")
    func enterAction() throws {
        let badge = try #require(scene.customNode(id: "badge") as? any TerminalInteractiveNode)
        #expect(badge.handle(.enter) == .custom(id: "badge", name: "pressed", value: "OK"))
        #expect(badge.handle(.escape) == nil)
    }

    @Test("two badges with the same text are equal, so an unchanged scene is not redrawn")
    func equality() {
        #expect(Node.custom(Badge(text: "OK")) == Node.custom(Badge(text: "OK")))
        #expect(Node.custom(Badge(text: "OK")) != Node.custom(Badge(text: "NO")))
    }
}
