// ParameterTests.swift
// SwiftCLIKitPlayground: how a parameter changes (RED first).

import Testing
@testable import SwiftCLIKitPlayground

/// Whether `value` is within a rounding error of `expected`.
private func isClose(_ value: Double?, _ expected: Double) -> Bool {
    guard let value else { return false }
    return abs(value - expected) < 1e-9
}

@Suite("DemoParameter")
struct ParameterTests {

    @Test("a number steps up and down by its step")
    func steps() {
        var param = DemoParameter(name: "value", value: .number(0.5, min: 0, max: 1, step: 0.25))
        param.adjust(by: 1)
        #expect(isClose(param.numberValue, 0.75))
        param.adjust(by: -1)
        param.adjust(by: -1)
        #expect(isClose(param.numberValue, 0.25))
    }

    @Test("a number stops at its range and does not wrap")
    func clamps() {
        var param = DemoParameter(name: "n", value: .number(1, min: 0, max: 1, step: 0.5))
        param.adjust(by: 1)
        #expect(isClose(param.numberValue, 1))
        var other = DemoParameter(name: "n", value: .number(0, min: 0, max: 1, step: 0.5))
        other.adjust(by: -1)
        #expect(isClose(other.numberValue, 0))
    }

    @Test("a toggle flips either way")
    func toggles() {
        var param = DemoParameter(name: "t", value: .toggle(false))
        param.adjust(by: 1)
        #expect(param.flagValue)
        param.adjust(by: -1)
        #expect(!param.flagValue)
    }

    @Test("a choice wraps around both ways")
    func choices() {
        var param = DemoParameter(name: "c", value: .choice(["a", "b", "c"], index: 2))
        param.adjust(by: 1)
        #expect(param.choiceValue == "a")
        param.adjust(by: -1)
        #expect(param.choiceValue == "c")
    }

    @Test("a choice with no options, and a non-finite or zero step, change nothing and do not trap")
    func degenerate() {
        var empty = DemoParameter(name: "c", value: .choice([], index: 0))
        empty.adjust(by: 1)
        #expect(empty.choiceValue == "")
        var bad = DemoParameter(name: "n", value: .number(0.5, min: 0, max: 1, step: .nan))
        bad.adjust(by: 1)
        #expect(isClose(bad.numberValue, 0.5))
    }

    @Test("display text shows the value the way a person reads it")
    func display() {
        #expect(DemoParameter(name: "n", value: .number(0.6, min: 0, max: 1, step: 0.1)).display == "0.6")
        #expect(DemoParameter(name: "n", value: .number(40, min: 0, max: 100, step: 10)).display == "40")
        #expect(DemoParameter(name: "t", value: .toggle(true)).display == "on")
        #expect(DemoParameter(name: "c", value: .choice(["left", "right"], index: 1)).display == "right")
    }

    @Test("values are read by name, with a safe answer for a name that is not there")
    func values() {
        let values = DemoValues(parameters: [
            DemoParameter(name: "n", value: .number(3, min: 0, max: 9, step: 1)),
            DemoParameter(name: "t", value: .toggle(true)),
            DemoParameter(name: "c", value: .choice(["x", "y"], index: 1)),
        ])
        #expect(isClose(values.number("n"), 3))
        #expect(values.integer("n") == 3)
        #expect(values.flag("t"))
        #expect(values.choice("c") == "y")
        #expect(isClose(values.number("missing"), 0))
        #expect(!values.flag("missing"))
        #expect(values.choice("missing") == "")
    }

    @Test("an integer read of an out-of-range number is clamped, never a trap")
    func integerSafety() {
        let huge = DemoValues(parameters: [DemoParameter(name: "n", value: .number(1e300, min: 0, max: 1e301, step: 1))])
        #expect(huge.integer("n") == 1_000_000)
        let nan = DemoValues(parameters: [DemoParameter(name: "n", value: .number(.nan, min: 0, max: 1, step: 1))])
        #expect(nan.integer("n") == 0)
    }
}
