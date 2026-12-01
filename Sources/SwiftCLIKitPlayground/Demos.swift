// Demos.swift
// SwiftCLIKitPlayground
//
// One demo per `Node` case: what it is, what a person can change, and the node it builds from the current values. A test reads
// `Node.swift` and fails if a case has no demo.

import Foundation
import SwiftCLIKit
import SwiftGUIKit
import DesignTokens

/// How the demo list is grouped.
enum DemoGroup: String, CaseIterable, Sendable {
    case input, display, layout, feedback, data
}

/// A demo of one or more `Node` cases.
struct DemoDescriptor: Sendable, Identifiable {
    let id: String
    let title: String
    let group: DemoGroup
    /// The `Node` case names this demo shows, for the completeness test.
    let covers: [String]
    let parameters: [DemoParameter]
    let build: @Sendable (DemoValues) -> Node
    /// For a demo that reads the design context (the surfaces demo reads the theme in force); `build` then draws a fallback.
    var buildInContext: (@Sendable (DemoValues, DesignContext) -> Node)? = nil

    var defaultValues: DemoValues { DemoValues(parameters: parameters) }

    /// The node to draw in `context`: the context-aware one if the demo has it, else `build`.
    func render(_ values: DemoValues, in context: DesignContext) -> Node {
        buildInContext?(values, context) ?? build(values)
    }
}

private func number(_ name: String, _ value: Double, _ low: Double, _ high: Double, _ step: Double) -> DemoParameter {
    DemoParameter(name: name, value: .number(value, min: low, max: high, step: step))
}
private func toggle(_ name: String, _ isOn: Bool) -> DemoParameter {
    DemoParameter(name: name, value: .toggle(isOn))
}
private func choice(_ name: String, _ options: [String], _ index: Int = 0) -> DemoParameter {
    DemoParameter(name: name, value: .choice(options, index: index))
}

/// A bracketed label, standing for any node a package adds: it supplies only a fallback.
private struct Badge: RenderableNode, Equatable {
    let text: String
    var kind: String { "badge" }
    func fallback() -> Node { .paragraph(text: "[ \(text) ]", alignment: .left, wrap: false, color: .accent) }
}

/// A deterministic series, so a demo looks the same every run.
private func series(_ count: Int) -> [Double] {
    (0..<Swift.max(count, 0)).map { 5 + 4 * sin(Double($0) * 0.6) }
}

private func text(_ content: String, _ color: GUIColorRole = .label) -> Node {
    .paragraph(text: content, alignment: .left, wrap: false, color: color)
}

/// A colour as the playground shows it.
private func hex(_ color: Color) -> String {
    switch color {
    case .truecolor(let r, let g, let b):
        func two(_ v: UInt8) -> String { let d = String(v, radix: 16, uppercase: true); return d.count < 2 ? "0" + d : d }
        return "#" + two(r) + two(g) + two(b)
    case .defaultColor: return "terminal default"
    case .ansi8(let c): return "ansi \(c)"
    case .ansi256(let n): return "256-colour \(n)"
    }
}

/// What the theme in force says a surface is, as the terminal can show it (the surface layer's cell-level approximation).
private func surfaceSummary(role: String, state: String, context: DesignContext) -> Node {
    let resolver = TerminalTokenResolver()
    let surfaceRole = SurfaceRole(rawValue: role) ?? .panel
    let componentState = ComponentState(rawValue: state) ?? .rest
    var lines = [text("theme: \(context.theme?.id ?? "default")", .secondaryLabel)]
    if let surface = resolver.surface(surfaceRole, state: componentState, in: context) {
        lines.append(text("corner: \(surface.corner == .rounded ? "rounded" : "square")"))
        lines.append(text("edge: " + (surface.edge.map { "\($0.weight == .heavy ? "heavy" : "single") \(hex($0.color))" } ?? "none")))
        lines.append(text("fill: " + (surface.fill.map(hex) ?? "none")))
        lines.append(text("ink: \(hex(surface.ink))"))
    } else {
        lines.append(text("this theme has no recipe for \(role)", .secondaryLabel))
    }
    if let controls = resolver.windowControls(in: context) {
        lines.append(text("window controls: \(controls.leading.map(\.rawValue).joined(separator: ", ")) | \(controls.trailing.map(\.rawValue).joined(separator: ", "))"))
    } else {
        lines.append(text("window controls: none", .secondaryLabel))
    }
    return .stack(axis: .vertical, spacing: .xs, children: lines.map { StackChild($0, size: .fit) })
}

enum Demos {
    static let all: [DemoDescriptor] = [
        DemoDescriptor(id: "gauge", title: "Gauge", group: .feedback, covers: ["gauge"],
                       parameters: [number("value", 0.6, 0, 1, 0.1), toggle("label", true)],
                       build: { v in .gauge(ratio: v.number("value"), label: v.flag("label") ? "Load" : nil, fill: .accent, track: .secondaryLabel) }),
        DemoDescriptor(id: "progress", title: "Progress bar", group: .feedback, covers: ["progressBar"],
                       parameters: [number("current", 40, 0, 100, 10), toggle("percentage", true)],
                       build: { v in .progressBar(current: v.number("current"), total: 100, showPercentage: v.flag("percentage"), color: .accent) }),
        DemoDescriptor(id: "sparkline", title: "Sparkline", group: .display, covers: ["sparkline"],
                       parameters: [number("points", 15, 5, 30, 5)],
                       build: { v in .sparkline(data: series(v.integer("points")), max: nil, color: .accent) }),
        DemoDescriptor(id: "bar-chart", title: "Bar chart", group: .display, covers: ["barChart"],
                       parameters: [number("bars", 4, 2, 6, 1), toggle("values", true), number("width", 3, 1, 5, 1)],
                       build: { v in
                           let bars = series(v.integer("bars")).enumerated().map { BarValue(label: "b\($0.offset + 1)", value: $0.element) }
                           return .barChart(bars: bars, barWidth: v.integer("width"), barGap: 1, max: nil, showValues: v.flag("values"), color: .accent)
                       }),
        DemoDescriptor(id: "paragraph", title: "Paragraph", group: .display, covers: ["paragraph"],
                       parameters: [choice("alignment", ["left", "center", "right"]), toggle("wrap", true)],
                       build: { v in
                           let alignment: Paragraph.Alignment = v.choice("alignment") == "center" ? .center : (v.choice("alignment") == "right" ? .right : .left)
                           return .paragraph(text: "A paragraph wraps at the width it is given and aligns as it is told.", alignment: alignment, wrap: v.flag("wrap"), color: .label)
                       }),
        DemoDescriptor(id: "calendar", title: "Calendar", group: .display, covers: ["calendar"],
                       parameters: [number("month", 11, 1, 12, 1), number("day", 15, 1, 28, 1), toggle("weeks", false)],
                       build: { v in .calendar(year: 2026, month: v.integer("month"), selectedDay: v.integer("day"), highlightedDays: [1, 8], showWeekNumbers: v.flag("weeks"), color: .accent) }),
        DemoDescriptor(id: "custom", title: "Custom node", group: .display, covers: ["custom"],
                       parameters: [choice("text", ["New", "Beta", "Done"])],
                       build: { v in .custom(Badge(text: v.choice("text"))) }),
        DemoDescriptor(id: "checkbox", title: "Checkbox", group: .input, covers: ["checkbox"],
                       parameters: [toggle("checked", true)],
                       build: { v in .checkbox(isChecked: v.flag("checked"), label: "Remember me", id: "demo", color: .label) }),
        DemoDescriptor(id: "radio", title: "Radio group", group: .input, covers: ["radioGroup"],
                       parameters: [number("selected", 1, 0, 2, 1)],
                       build: { v in .radioGroup(options: ["Small", "Medium", "Large"], selectedIndex: v.integer("selected"), id: "demo", color: .label) }),
        DemoDescriptor(id: "dropdown", title: "Dropdown", group: .input, covers: ["dropdown"],
                       parameters: [toggle("expanded", false), number("selected", 0, 0, 2, 1)],
                       build: { v in .dropdown(label: "Size", options: ["Small", "Medium", "Large"], selectedIndex: v.integer("selected"),
                                        isExpanded: v.flag("expanded"), id: "demo", color: .label) }),
        DemoDescriptor(id: "text-field", title: "Text field", group: .input, covers: ["textField"],
                       parameters: [choice("text", ["", "Ada", "Ada Lovelace"], 1)],
                       build: { v in .textField(label: "Name", placeholder: "your name", text: v.choice("text"), id: "demo", color: .label) }),
        DemoDescriptor(id: "text-area", title: "Text area", group: .input, covers: ["textArea"],
                       parameters: [number("scroll", 0, 0, 3, 1)],
                       build: { v in .textArea(text: "one\ntwo\nthree\nfour\nfive\nsix", scrollOffset: v.integer("scroll"), id: "demo", color: .label, label: "Notes") }),
        DemoDescriptor(id: "menu", title: "Menu", group: .input, covers: ["menu"],
                       parameters: [number("selected", 0, 0, 3, 1)],
                       build: { v in .menu(items: [MenuEntry(label: "Open", keyHint: "o"), MenuEntry(label: "Save", keyHint: "s"),
                                                   MenuEntry(label: "Export", enabled: false), MenuEntry(label: "Quit", keyHint: "q")],
                                           selectedIndex: v.integer("selected"), id: "demo", color: .label) }),
        DemoDescriptor(id: "form", title: "Form", group: .input, covers: ["form"],
                       parameters: [number("focused", 0, 0, 2, 1), toggle("error", false)],
                       build: { v in .form(fields: [FormFieldData(id: "name", label: "Name", value: "Ada"), FormFieldData(id: "email", label: "Email", value: "ada@example.org"),
                                                    FormFieldData(id: "city", label: "City", value: "London")],
                                           focusedIndex: v.integer("focused"), errors: v.flag("error") ? ["email": "Not an address"] : [:], color: .label) }),
        DemoDescriptor(id: "stack", title: "Stack, spacer, padding", group: .layout, covers: ["stack", "spacer", "padding"],
                       parameters: [choice("axis", ["vertical", "horizontal"]), choice("spacing", ["xs", "s", "m"], 1)],
                       build: { v in
                           let spacing: SpaceToken = v.choice("spacing") == "xs" ? .xs : (v.choice("spacing") == "m" ? .m : .s)
                           return .stack(axis: v.choice("axis") == "horizontal" ? .horizontal : .vertical, spacing: spacing, children: [
                               StackChild(text("first"), size: .fit), StackChild(.spacer, size: .fixed(1)),
                               StackChild(.padding(.s, child: text("padded", .accent)), size: .fit), StackChild(text("last"), size: .fit),
                           ])
                       }),
        DemoDescriptor(id: "block", title: "Block", group: .layout, covers: ["block"],
                       parameters: [choice("borders", ["all", "top and bottom", "none"]), toggle("title", true), choice("alignment", ["left", "center", "right"])],
                       build: { v in
                           let borders: BorderSet = v.choice("borders") == "all" ? .all : (v.choice("borders") == "none" ? .none : [.top, .bottom])
                           let alignment: Paragraph.Alignment = v.choice("alignment") == "center" ? .center : (v.choice("alignment") == "right" ? .right : .left)
                           return .block(title: v.flag("title") ? "Block" : nil, borders: borders, boxDrawing: .unicode, titleAlignment: alignment, child: text("inside"))
                       }),
        DemoDescriptor(id: "tabs", title: "Tabs", group: .layout, covers: ["tabs"],
                       parameters: [number("active", 0, 0, 3, 1)],
                       build: { v in .tabs(titles: ["Live", "Archive", "Review", "Settings"], activeIndex: v.integer("active"), separator: "  ", underline: nil, id: "demo", color: .accent) }),
        DemoDescriptor(id: "scrollbar", title: "Scrollbar", group: .layout, covers: ["scrollbar"],
                       parameters: [number("offset", 0, 0, 80, 10), choice("orientation", ["vertical", "horizontal"])],
                       build: { v in .scrollbar(orientation: v.choice("orientation") == "horizontal" ? .horizontal : .vertical, contentLength: 100, viewportSize: 20,
                                                offset: v.integer("offset"), trackColor: .secondaryLabel, thumbColor: .accent) }),
        DemoDescriptor(id: "surfaces", title: "Surface recipes", group: .layout, covers: [],
                       parameters: [choice("role", ["window", "panel", "button", "field", "menu"], 1), choice("state", ["rest", "hover", "active", "focus"])],
                       build: { _ in text("Surface recipes are read from the theme in force.", .secondaryLabel) },
                       buildInContext: { v, context in surfaceSummary(role: v.choice("role"), state: v.choice("state"), context: context) }),
        DemoDescriptor(id: "list", title: "List", group: .data, covers: ["list"],
                       parameters: [number("selected", 0, 0, 7, 1), toggle("scrollbar", true)],
                       build: { v in .list(items: (1...8).map { "Item \($0)" }, selectedIndex: v.integer("selected"), scrollOffset: 0,
                                        itemColor: .label, showScrollbar: v.flag("scrollbar"), id: "demo") }),
        DemoDescriptor(id: "tree", title: "Tree", group: .data, covers: ["tree"],
                       parameters: [toggle("expanded", true), number("indent", 2, 1, 4, 1)],
                       build: { v in .tree(roots: [TreeDisplayNode(text: "Sources", id: "src", children: [TreeDisplayNode(text: "main.swift",
                                        id: "main"), TreeDisplayNode(text: "Model.swift", id: "model")]),
                                                   TreeDisplayNode(text: "Tests", id: "tests")],
                                           expanded: v.flag("expanded") ? ["src"] : [], selected: "src", scrollOffset: 0, indentWidth: v.integer("indent"), itemColor: .label, id: "demo") }),
        DemoDescriptor(id: "table", title: "Table", group: .data, covers: ["table"],
                       parameters: [number("row", 0, 0, 2, 1), toggle("sorted", false)],
                       build: { v in .table(headers: ["Name", "Qty"], widths: [.fixed(12), .fixed(6)], cells: [["Apples", "3"], ["Pears", "12"], ["Plums", "7"]],
                                            selectedRow: v.integer("row"), scrollOffset: 0, sort: v.flag("sorted") ? TableSort(column: 1, ascending: true) : nil,
                                            headerColor: .accent, rowColor: .label, id: "demo") }),
    ]
}
