// DemoRegistryTests.swift
// SwiftCLIKitPlayground: the demos cover every Node case, and render everywhere (RED first).
// Design: project/plans/proposals/2026-11-29_Playground_Slice1.md.

import Testing
import Foundation
import SwiftCLIKit
import SwiftGUIKit
import DesignTokens
@testable import SwiftCLIKitPlayground

/// The `case` names declared in `Node`, read from the source, so a new case with no demo fails here.
private func nodeCaseNames() throws -> [String] {
    var url = URL(fileURLWithPath: #filePath)
    for _ in 0..<3 { url.deleteLastPathComponent() }
    let source = try String(contentsOf: url.appendingPathComponent("Sources/SwiftGUIKit/Node.swift"), encoding: .utf8)
    var names: [String] = []
    var inNode = false
    for line in source.split(whereSeparator: \.isNewline) {
        if line.hasPrefix("public indirect enum Node") { inNode = true; continue }
        if inNode, line == "}" { break }
        guard inNode, line.hasPrefix("    case ") else { continue }
        let rest = line.dropFirst("    case ".count)
        names.append(String(rest.prefix { $0.isLetter || $0.isNumber }))
    }
    return names
}

@Suite("The demo registry")
struct DemoRegistryTests {

    @Test("every Node case is covered by some demo")
    func coversEveryNodeCase() throws {
        let cases = try nodeCaseNames()
        #expect(cases.count >= 23)   // the scan found the enum
        let covered = Set(Demos.all.flatMap(\.covers))
        let missing = cases.filter { !covered.contains($0) }
        #expect(missing.isEmpty, "no demo for: \(missing)")
    }

    @Test("a demo claims only Node cases that exist")
    func claimsAreReal() throws {
        let cases = Set(try nodeCaseNames())
        for demo in Demos.all {
            for claim in demo.covers { #expect(cases.contains(claim), "\(demo.id) claims \(claim)") }
        }
    }

    @Test("ids are unique and every group has at least one demo")
    func shape() {
        #expect(Set(Demos.all.map(\.id)).count == Demos.all.count)
        for group in DemoGroup.allCases { #expect(Demos.all.contains { $0.group == group }, "\(group)") }
    }

    @Test("a demo's parameters have unique names")
    func parameterNames() {
        for demo in Demos.all {
            let names = demo.parameters.map(\.name)
            #expect(Set(names).count == names.count, "\(demo.id)")
        }
    }
}

@Suite("Every demo renders")
struct DemoRenderingTests {

    private func drawn(_ node: Node, context: DesignContext) -> [String] {
        var frame = Frame(buffer: CellBuffer(width: 60, height: 20), rect: Rect(x: 0, y: 0, width: 60, height: 20))
        CellRenderer(resolver: TerminalTokenResolver(), context: context).render(node, into: &frame)
        return (0..<20).map { y in String((0..<60).map { frame.cellBuffer[$0, y].character }) }
    }

    private func somethingVisible(_ rows: [String]) -> Bool {
        rows.contains { $0.contains { !$0.isWhitespace } }
    }

    @Test("in every colour depth, glyph capability, contrast and appearance")
    func everyContext() {
        let depths: [ColorCapability] = [.none, .basic, .extended, .truecolor]
        let glyphs: [DesignContext.GlyphCapability] = [.ascii, .unicode]
        let appearances: [DesignContext.Appearance] = [.light, .dark, .highContrast]
        for demo in Demos.all {
            for depth in depths { for glyph in glyphs { for contrast in [false, true] { for appearance in appearances {
                let context = DesignContext(appearance: appearance, colorDepth: depth, glyphCapability: glyph, increasedContrast: contrast)
                #expect(somethingVisible(drawn(demo.render(demo.defaultValues, in: context), context: context)), "\(demo.id) \(depth) \(glyph) \(contrast) \(appearance)")
            } } } }
        }
    }

    @Test("under every theme")
    func everyTheme() {
        for theme in Theme.all {
            let context = DesignContext.terminalTruecolor.with(theme: theme)
            for demo in Demos.all {
                #expect(somethingVisible(drawn(demo.render(demo.defaultValues, in: context), context: context)), "\(demo.id) \(theme.id)")
            }
        }
    }

    @Test("with every parameter at its smallest and its largest")
    func parameterExtremes() {
        for demo in Demos.all {
            for parameter in demo.parameters {
                for pick in [ParameterPick.lowest, .highest] {
                    var values = demo.defaultValues
                    values.set(parameter.name, to: pick)
                    #expect(somethingVisible(drawn(demo.render(values, in: .terminalTruecolor), context: .terminalTruecolor)), "\(demo.id) \(parameter.name) \(pick)")
                }
            }
        }
    }
}

@Suite("The surfaces demo")
struct SurfacesDemoTests {

    private func lines(_ node: Node, context: DesignContext) -> [String] {
        var frame = Frame(buffer: CellBuffer(width: 60, height: 20), rect: Rect(x: 0, y: 0, width: 60, height: 20))
        CellRenderer(resolver: TerminalTokenResolver(), context: context).render(node, into: &frame)
        return (0..<20).map { y in String((0..<60).map { frame.cellBuffer[$0, y].character }).trimmingCharacters(in: .whitespaces) }
    }

    @Test("it reports the corner of the recipe the theme in force has for each role, or says there is none")
    func readsTheTheme() throws {
        let demo = try #require(Demos.all.first { $0.id == "surfaces" })
        var checkedRecipe = 0
        var checkedNone = 0
        for theme in Theme.all {
            let context = DesignContext.terminalTruecolor.with(theme: theme)
            for role in ["window", "panel", "button", "field", "menu"] {
                var values = demo.defaultValues
                values.setChoice("role", to: role)
                values.setChoice("state", to: "rest")
                let shown = lines(demo.render(values, in: context), context: context)
                #expect(shown.contains("theme: \(theme.id)"))
                if let recipe = theme.surfaces?.recipes[SurfaceRole(rawValue: role) ?? .panel]?[.rest] {
                    let square: Bool
                    if case .uniform(let radius) = recipe.radius, radius <= 0 { square = true } else { square = false }
                    #expect(shown.contains("corner: \(square ? "square" : "rounded")"), "\(theme.id) \(role)")
                    checkedRecipe += 1
                } else {
                    #expect(shown.contains("this theme has no recipe for \(role)"), "\(theme.id) \(role)")
                    checkedNone += 1
                }
            }
        }
        #expect(checkedRecipe > 0)
        #expect(checkedNone > 0)
    }

    @Test("it names the window controls of a theme that has them, and none for one that has not")
    func controls() throws {
        let demo = try #require(Demos.all.first { $0.id == "surfaces" })
        let system7 = try #require(Theme.all.first { $0.id == "system7" })
        let bare = try #require(Theme.all.first { $0.windowControls == nil })
        let withControls = DesignContext.terminalTruecolor.with(theme: system7)
        let without = DesignContext.terminalTruecolor.with(theme: bare)
        #expect(lines(demo.render(demo.defaultValues, in: withControls), context: withControls).contains("window controls: close | zoom"))
        #expect(lines(demo.render(demo.defaultValues, in: without), context: without).contains("window controls: none"))
    }
}
