// PlaygroundModel.swift
// SwiftCLIKitPlayground
//
// The playground's state and what each key does to it. Pure: no terminal, no clock, so a test drives it with keys.

import SwiftCLIKit
import SwiftGUIKit
import DesignTokens

/// A key the help line names, and what the help line calls it.
struct DocumentedKey {
    let key: Key
    let label: String
}

/// Which lesson step the person is on.
struct ActiveLesson: Sendable, Equatable {
    let lessonID: String
    var step: Int
}

struct PlaygroundModel: Sendable, Equatable {
    enum Focus: Sendable, Equatable {
        /// Moving through the list of demos.
        case browsing
        /// Changing the parameters of the demo.
        case parameters
    }

    /// What a key tells the app to do next.
    enum Outcome: Sendable, Equatable {
        case keepGoing
        case quit
    }

    private(set) var cursor = 0
    private(set) var focus = Focus.browsing
    private(set) var parameterIndex = 0
    private(set) var values: DemoValues
    private(set) var themeID: String
    private var depthIndex = 0
    private var useAscii = false
    private var contrast = false
    private var appearanceIndex = 0
    private(set) var lesson: ActiveLesson?
    /// What the terminal said its colours are, once known; the context carries it so the accent can be fitted.
    var terminalColors: TerminalColors?

    private static let depths: [ColorCapability] = [.truecolor, .extended, .basic, .none]
    private static let appearances: [DesignContext.Appearance] = [.dark, .light, .highContrast]

    init() {
        values = Demos.all[0].defaultValues
        themeID = Theme.all.first { $0.id == "swiss" }?.id ?? Theme.all.first?.id ?? ""
    }

    /// The keys the help line names, in the order it names them.
    static let documentedKeys: [DocumentedKey] = [
        DocumentedKey(key: .arrowDown, label: "↑/↓ browse"),
        DocumentedKey(key: .enter, label: "Enter change"),
        DocumentedKey(key: .tab, label: "Tab next"),
        DocumentedKey(key: .character("+"), label: "+/- adjust"),
        DocumentedKey(key: .character("t"), label: "t theme"),
        DocumentedKey(key: .character("c"), label: "c colours"),
        DocumentedKey(key: .character("g"), label: "g glyphs"),
        DocumentedKey(key: .character("i"), label: "i contrast"),
        DocumentedKey(key: .character("a"), label: "a appearance"),
        DocumentedKey(key: .character("l"), label: "l lesson"),
        DocumentedKey(key: .character("q"), label: "q quit"),
    ]

    /// The demo the cursor is on.
    var currentDemo: DemoDescriptor { Demos.all[cursor] }

    /// What an app built from this model would see: the chosen theme and the chosen capabilities.
    var context: DesignContext {
        DesignContext(
            appearance: Self.appearances[appearanceIndex],
            colorDepth: Self.depths[depthIndex],
            glyphCapability: useAscii ? .ascii : .unicode,
            increasedContrast: contrast,
            theme: Theme.all.first { $0.id == themeID },
            terminalColors: terminalColors)
    }

    // MARK: Keys

    /// Applies a key.
    mutating func handle(_ key: Key) -> Outcome {
        switch key {
        case .character("q"), .ctrlC:
            return .quit
        case .arrowDown, .character("j"):
            moveCursor(by: 1)
        case .arrowUp, .character("k"):
            moveCursor(by: -1)
        case .enter:
            focus = .parameters
        case .escape:
            focus = .browsing
        case .tab:
            if !values.parameters.isEmpty { parameterIndex = (parameterIndex + 1) % values.parameters.count }
        case .character("+"), .character("="), .arrowRight:
            adjust(by: 1)
        case .character("-"), .character("_"), .arrowLeft:
            adjust(by: -1)
        case .character("t"):
            moveTheme(forward: true)
        case .character("T"):
            moveTheme(forward: false)
        case .character("c"):
            depthIndex = (depthIndex + 1) % Self.depths.count
        case .character("g"):
            useAscii.toggle()
        case .character("i"):
            contrast.toggle()
        case .character("a"):
            appearanceIndex = (appearanceIndex + 1) % Self.appearances.count
        case .character("l"):
            if lesson == nil, let first = Lessons.all.first { startLesson(first) }
        case .character("n"):
            advanceLesson()
        default:
            break
        }
        return .keepGoing
    }

    private mutating func moveCursor(by delta: Int) {
        let next = Swift.min(Swift.max(cursor + delta, 0), Demos.all.count - 1)
        guard next != cursor else { return }
        cursor = next
        resetValues()
    }

    private mutating func resetValues() {
        values = currentDemo.defaultValues
        parameterIndex = 0
    }

    private mutating func adjust(by direction: Int) {
        guard values.parameters.indices.contains(parameterIndex) else { return }
        values.parameters[parameterIndex].adjust(by: direction)
    }

    private mutating func moveTheme(forward: Bool) {
        let catalog = ThemeCatalog()
        let moved = forward ? try? catalog.next(after: themeID) : try? catalog.previous(before: themeID)
        if let moved { themeID = moved.id }
    }

    // MARK: Lessons

    /// Starts `lesson` at its first step, showing that step's demo.
    mutating func startLesson(_ lesson: Lesson) {
        self.lesson = ActiveLesson(lessonID: lesson.id, step: 0)
        showCurrentStep()
    }

    /// The step the person is on, if a lesson is running.
    var currentStep: LessonStep? {
        guard let lesson, let source = Lessons.all.first(where: { $0.id == lesson.lessonID }),
              source.steps.indices.contains(lesson.step) else { return nil }
        return source.steps[lesson.step]
    }

    /// Whether the current step's check holds now.
    var stepPassed: Bool {
        guard let step = currentStep else { return false }
        switch step.check {
        case .parameter(let name, let atLeast):
            return values.number(name) >= atLeast
        }
    }

    private mutating func advanceLesson() {
        guard var active = lesson, stepPassed,
              let source = Lessons.all.first(where: { $0.id == active.lessonID }),
              active.step + 1 < source.steps.count else { return }
        active.step += 1
        lesson = active
        showCurrentStep()
    }

    private mutating func showCurrentStep() {
        guard let step = currentStep, let index = Demos.all.firstIndex(where: { $0.id == step.demo }) else { return }
        cursor = index
        resetValues()
        focus = .parameters
        if case .parameter(let name, _) = step.check, let position = values.parameters.firstIndex(where: { $0.name == name }) {
            parameterIndex = position
        }
    }
}
