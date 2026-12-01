// ModelTests.swift
// SwiftCLIKitPlayground: browsing, adjusting, themes and lessons (RED first).
// The first test is the validation trace from the parent proposal: its expected values are read from the model and from the
// widget's own parameter, never typed as a rendering.

import Testing
import SwiftCLIKit
import SwiftGUIKit
import DesignTokens
@testable import SwiftCLIKitPlayground

@Suite("PlaygroundModel")
struct ModelTests {

    @Test("it starts on the first demo, browsing, in the default context")
    func start() {
        let model = PlaygroundModel()
        #expect(model.focus == .browsing)
        #expect(model.cursor == 0)
        #expect(model.currentDemo.id == Demos.all[0].id)
        #expect(model.context.colorDepth == .truecolor)
    }

    @Test("down moves the cursor and the demo beside it; up goes back; neither leaves the list")
    func browse() {
        var model = PlaygroundModel()
        _ = model.handle(.arrowDown)
        _ = model.handle(.arrowDown)
        _ = model.handle(.arrowDown)
        #expect(model.cursor == 3)
        #expect(model.currentDemo.id == Demos.all[3].id)
        _ = model.handle(.arrowUp)
        #expect(model.cursor == 2)
        for _ in 0..<100 { _ = model.handle(.arrowUp) }
        #expect(model.cursor == 0)
        for _ in 0..<(Demos.all.count + 20) { _ = model.handle(.arrowDown) }
        #expect(model.cursor == Demos.all.count - 1)
    }

    @Test("Enter focuses the parameters and Escape returns to the list")
    func focus() {
        var model = PlaygroundModel()
        _ = model.handle(.enter)
        #expect(model.focus == .parameters)
        _ = model.handle(.escape)
        #expect(model.focus == .browsing)
    }

    @Test("validation trace: down three times, Enter, then + raises the first parameter by its step, and the node follows it")
    func trace() throws {
        var model = PlaygroundModel()
        for _ in 0..<3 { _ = model.handle(.arrowDown) }
        _ = model.handle(.enter)
        let before = try #require(model.values.parameters.first { $0.numberValue != nil })
        guard case .number(let start, _, let top, let step) = before.value else {
            Issue.record("expected a number parameter")
            return
        }
        _ = model.handle(.character("+"))
        let after = try #require(model.values.parameters.first { $0.name == before.name })
        #expect(abs((after.numberValue ?? .nan) - Swift.min(start + step, top)) < 1e-9)
    }

    @Test("a demo's values reset when another demo is chosen")
    func resets() {
        var model = PlaygroundModel()
        _ = model.handle(.enter)
        _ = model.handle(.character("+"))
        _ = model.handle(.escape)
        _ = model.handle(.arrowDown)
        #expect(model.values == model.currentDemo.defaultValues)
    }

    @Test("Tab moves to the next parameter and wraps")
    func tab() {
        var model = PlaygroundModel()
        // find a demo with at least two parameters
        while model.currentDemo.parameters.count < 2 { _ = model.handle(.arrowDown) }
        _ = model.handle(.enter)
        #expect(model.parameterIndex == 0)
        _ = model.handle(.tab)
        #expect(model.parameterIndex == 1)
        for _ in 0..<(model.currentDemo.parameters.count - 1) { _ = model.handle(.tab) }
        #expect(model.parameterIndex == 0)
    }

    @Test("t moves to the next theme in the catalogue's order, T the previous, and the context follows")
    func themes() throws {
        var model = PlaygroundModel()
        let first = model.themeID
        let next = try ThemeCatalog().next(after: first).id
        _ = model.handle(.character("t"))
        #expect(model.themeID == next)
        #expect(model.context.theme?.id == next)
        _ = model.handle(.character("T"))
        #expect(model.themeID == first)
    }

    @Test("c, g, i and a cycle the colour depth, the glyphs, the contrast and the appearance")
    func contexts() {
        var model = PlaygroundModel()
        let depth = model.context.colorDepth
        _ = model.handle(.character("c"))
        #expect(model.context.colorDepth != depth)
        for _ in 0..<3 { _ = model.handle(.character("c")) }
        #expect(model.context.colorDepth == depth)
        let glyphs = model.context.glyphCapability
        _ = model.handle(.character("g"))
        #expect(model.context.glyphCapability != glyphs)
        #expect(!model.context.increasedContrast)
        _ = model.handle(.character("i"))
        #expect(model.context.increasedContrast)
        let appearance = model.context.appearance
        _ = model.handle(.character("a"))
        #expect(model.context.appearance != appearance)
    }

    @Test("detected terminal colours are carried in the context, so the accent can be fitted")
    func colours() {
        var model = PlaygroundModel()
        #expect(model.context.terminalColors == nil)
        let white = TerminalColors(background: TerminalRGB(r: 255, g: 255, b: 255), foreground: TerminalRGB(r: 0, g: 0, b: 0), isDark: false, confidence: .queried)
        model.terminalColors = white
        #expect(model.context.terminalColors == white)
    }

    @Test("q quits, from either focus; other keys do not")
    func quit() {
        var model = PlaygroundModel()
        #expect(model.handle(.character("x")) == .keepGoing)
        #expect(model.handle(.character("q")) == .quit)
        _ = model.handle(.enter)
        #expect(model.handle(.character("q")) == .quit)
    }

    @Test("every key the help line names does something")
    func helpIsTrue() {
        for key in PlaygroundModel.documentedKeys {
            var model = PlaygroundModel()
            _ = model.handle(.arrowDown)
            let before = model
            _ = model.handle(key.key)
            #expect(model != before || key.key == .character("q") || key.key == .escape, "\(key.label)")
        }
    }
}

@Suite("Lessons")
struct LessonTests {

    @Test("every lesson step names a demo that exists and a parameter that demo has")
    func stepsAreReal() {
        #expect(!Lessons.all.isEmpty)
        for lesson in Lessons.all {
            #expect(!lesson.steps.isEmpty, "\(lesson.id)")
            for step in lesson.steps {
                guard let demo = Demos.all.first(where: { $0.id == step.demo }) else {
                    Issue.record("\(lesson.id) names a demo that does not exist: \(step.demo)")
                    continue
                }
                if case .parameter(let name, _) = step.check {
                    #expect(demo.parameters.contains { $0.name == name }, "\(lesson.id): \(name)")
                }
            }
        }
    }

    @Test("a step's check passes only when the parameter reaches the asked value")
    func checks() throws {
        var model = PlaygroundModel()
        model.startLesson(Lessons.all[0])
        let step = try #require(model.currentStep)
        #expect(!model.stepPassed)
        // drive the step's own parameter to the value its check wants
        for _ in 0..<50 where !model.stepPassed {
            if model.focus == .browsing { _ = model.handle(.enter) }
            _ = model.handle(.character("+"))
        }
        #expect(model.stepPassed, "\(step.prose)")
    }

    @Test("n moves to the next step only after the check passes, then the demo for that step is shown")
    func advance() throws {
        var model = PlaygroundModel()
        model.startLesson(Lessons.all[0])
        let first = try #require(model.currentStep)
        _ = model.handle(.character("n"))
        #expect(model.currentStep == first)           // check not passed: no move
        for _ in 0..<50 where !model.stepPassed {
            if model.focus == .browsing { _ = model.handle(.enter) }
            _ = model.handle(.character("+"))
        }
        _ = model.handle(.character("n"))
        if Lessons.all[0].steps.count > 1 {
            #expect(model.currentStep != first)
            #expect(model.currentDemo.id == model.currentStep?.demo)
        }
    }
}
