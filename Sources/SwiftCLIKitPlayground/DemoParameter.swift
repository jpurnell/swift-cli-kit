// DemoParameter.swift
// SwiftCLIKitPlayground
//
// What a person can change on a demo: a number with a range, a toggle, or a choice. Pure values, no terminal.

import Foundation

/// A property of a demo that the person can change.
struct DemoParameter: Sendable, Equatable {
    /// The kinds of value, each with the rule for how it changes.
    enum Value: Sendable, Equatable {
        /// A number that steps by `step` between `min` and `max` and stops at both.
        case number(Double, min: Double, max: Double, step: Double)
        /// On or off.
        case toggle(Bool)
        /// One of several options, wrapping at either end.
        case choice([String], index: Int)
    }

    let name: String
    var value: Value

    /// Moves the value one step: `+1` up, `-1` down. A number stops at its range; a choice wraps; a number whose step is zero or not
    /// finite, and a choice with no options, do not change.
    mutating func adjust(by direction: Int) {
        switch value {
        case .number(let current, let low, let high, let step):
            guard current.isFinite, low.isFinite, high.isFinite, step.isFinite, step > 0, high >= low else { return }
            let moved = current + step * Double(direction < 0 ? -1 : 1)
            let rounded = (moved * 1_000_000).rounded() / 1_000_000
            value = .number(Swift.min(Swift.max(rounded, low), high), min: low, max: high, step: step)
        case .toggle(let isOn):
            value = .toggle(!isOn)
        case .choice(let options, let index):
            guard !options.isEmpty else { return }
            let count = options.count
            let next = ((index + (direction < 0 ? -1 : 1)) % count + count) % count
            value = .choice(options, index: next)
        }
    }

    /// The number, for a number parameter.
    var numberValue: Double? {
        guard case .number(let current, _, _, _) = value else { return nil }
        return current
    }

    /// Whether a toggle is on; `false` for any other kind.
    var flagValue: Bool {
        guard case .toggle(let isOn) = value else { return false }
        return isOn
    }

    /// The chosen option, for a choice parameter; empty for any other kind or for no options.
    var choiceValue: String {
        guard case .choice(let options, let index) = value, options.indices.contains(index) else { return "" }
        return options[index]
    }

    /// The value as a person reads it: `40`, `0.6`, `on`, `right`.
    var display: String {
        switch value {
        case .number(let current, _, _, _):
            guard current.isFinite else { return "?" }
            let rounded = (current * 100).rounded() / 100
            if rounded == rounded.rounded(), abs(rounded) < 1_000_000_000 { return String(Int(rounded)) }
            return "\(rounded)"
        case .toggle(let isOn):
            return isOn ? "on" : "off"
        case .choice:
            return choiceValue
        }
    }
}

/// A demo's parameters taken together, read by name.
struct DemoValues: Sendable, Equatable {
    var parameters: [DemoParameter]

    /// The number named `name`, or 0 if there is none.
    func number(_ name: String) -> Double {
        parameters.first { $0.name == name }?.numberValue ?? 0
    }

    /// The number named `name` as an integer: rounded, and clamped to ±1,000,000 so a bad value cannot trap; 0 if it is not a finite number.
    func integer(_ name: String) -> Int {
        let value = number(name)
        guard value.isFinite else { return 0 }
        return Int(Swift.min(Swift.max(value, -1_000_000), 1_000_000).rounded())
    }

    /// The toggle named `name`; `false` if there is none.
    func flag(_ name: String) -> Bool {
        parameters.first { $0.name == name }?.flagValue ?? false
    }

    /// The choice named `name`; empty if there is none.
    func choice(_ name: String) -> String {
        parameters.first { $0.name == name }?.choiceValue ?? ""
    }

    /// Sets the parameter `name` to the lowest or highest value it can take. Does nothing for an unknown name.
    mutating func set(_ name: String, to pick: ParameterPick) {
        guard let index = parameters.firstIndex(where: { $0.name == name }) else { return }
        switch parameters[index].value {
        case .number(_, let low, let high, let step):
            parameters[index].value = .number(pick == .lowest ? low : high, min: low, max: high, step: step)
        case .toggle:
            parameters[index].value = .toggle(pick == .highest)
        case .choice(let options, _):
            parameters[index].value = .choice(options, index: pick == .lowest ? 0 : Swift.max(options.count - 1, 0))
        }
    }
}

extension DemoValues {
    /// Picks the option named `option` of the choice parameter `name`. Does nothing for an unknown name or option.
    mutating func setChoice(_ name: String, to option: String) {
        guard let index = parameters.firstIndex(where: { $0.name == name }),
              case .choice(let options, _) = parameters[index].value,
              let position = options.firstIndex(of: option) else { return }
        parameters[index].value = .choice(options, index: position)
    }
}

/// Which end of a parameter's range.
enum ParameterPick: Sendable, Equatable {
    case lowest
    case highest
}
