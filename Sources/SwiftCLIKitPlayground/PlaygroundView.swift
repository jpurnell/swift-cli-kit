// PlaygroundView.swift
// SwiftCLIKitPlayground
//
// The playground as one Node: the demo list beside the demo, then its parameters, the context in force, the lesson, and the keys.

import SwiftCLIKit
import SwiftGUIKit

enum PlaygroundView {
    /// Rows the demo list shows at once.
    static let listRows = 14

    static func node(_ model: PlaygroundModel) -> Node {
        let demo = model.currentDemo
        let items = Demos.all.map { "\($0.group.rawValue): \($0.title)" }
        let list = Node.list(
            items: items, selectedIndex: model.cursor, scrollOffset: Swift.max(0, model.cursor - (listRows - 1)),
            itemColor: model.focus == .browsing ? .label : .secondaryLabel, showScrollbar: true, id: "demos")
        let body = Node.stack(axis: .horizontal, spacing: .xs, children: [
            StackChild(list, size: .fixed(30)),
            StackChild(.block(title: demo.title, borders: .all, boxDrawing: .unicode, titleAlignment: .left, child: demo.render(model.values, in: model.context)), size: .flex(1)),
        ])

        var rows: [StackChild] = [
            row("SwiftCLIKit playground", .accent),
            StackChild(body, size: .fixed(listRows)),
        ]
        for (index, parameter) in model.values.parameters.enumerated() {
            let marker = (model.focus == .parameters && index == model.parameterIndex) ? "▸" : "•"
            rows.append(row("\(marker) \(parameter.name): \(parameter.display)"))
        }
        rows.append(row(status(model), .secondaryLabel))
        if let step = model.currentStep {
            rows.append(row("\(model.stepPassed ? "✓" : "…") \(step.prose)" + (model.stepPassed ? "  (n: next)" : ""), .accent))
        }
        rows.append(row(helpLine(model), .secondaryLabel))
        return .stack(axis: .vertical, spacing: .xs, children: rows)
    }

    private static func row(_ text: String, _ color: GUIColorRole = .label) -> StackChild {
        StackChild(.paragraph(text: text, alignment: .left, wrap: false, color: color), size: .fit)
    }

    private static func status(_ model: PlaygroundModel) -> String {
        let context = model.context
        let depth: String
        switch context.colorDepth {
        case .none: depth = "mono"
        case .basic: depth = "16 colours"
        case .extended: depth = "256 colours"
        case .truecolor: depth = "truecolor"
        }
        let appearance: String
        switch context.appearance {
        case .light: appearance = "light"
        case .dark: appearance = "dark"
        case .highContrast: appearance = "high contrast"
        case .system: appearance = "system"
        }
        return "theme \(model.themeID) · \(depth) · \(context.glyphCapability == .ascii ? "ascii" : "unicode") · contrast \(context.increasedContrast ? "on" : "off") · \(appearance)"
    }

    private static func helpLine(_ model: PlaygroundModel) -> String {
        PlaygroundModel.documentedKeys.map(\.label).joined(separator: "  ")
    }
}
