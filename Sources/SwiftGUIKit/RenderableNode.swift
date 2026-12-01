// RenderableNode.swift
// SwiftGUIKit
//
// The extension point on the closed `Node` enum. A package that needs a node the library does not know conforms to
// `RenderableNode` and wraps it in `Node.custom`. Every surface can draw it through `fallback()`, a tree of standard nodes;
// a surface can do better by adopting its own refinement (`TerminalRenderableNode` here, `SwiftUIRenderableNode` in
// SwiftGUIKitSwiftUI). Design: project/plans/proposals/2026-11-28_NodeCustom.md.

import SwiftCLIKit

/// A node the library does not define, drawn on every surface through ``fallback()`` and, where a surface offers it, better.
///
/// Conform to `Equatable` to be compared by value; a node that is not `Equatable` is never the same as another, so it is always
/// redrawn.
public protocol RenderableNode: Sendable {
    /// A stable name for the kind, such as `"qr-code"`, used for equality and diagnostics.
    var kind: String { get }

    /// A stable id if the node is interactive, so the app can attribute actions to it; `nil` (the default) if it is not.
    var id: String? { get }

    /// Whether `other` is the same content. The default compares ``kind`` and then `==` when both are the same `Equatable` type;
    /// for a type that is not `Equatable` it is `false`.
    func isSame(as other: any RenderableNode) -> Bool

    /// Standard nodes that stand for this node on any surface with no special drawing for it.
    ///
    /// It must not itself be ``Node/custom(_:)``: a renderer draws such a fallback as nothing. A renderer may call this on
    /// every frame, so keep it cheap.
    func fallback() -> Node
}

public extension RenderableNode {
    /// Not interactive.
    var id: String? { nil }

    /// Never the same as another: a node that cannot be compared is always redrawn.
    func isSame(as other: any RenderableNode) -> Bool { false }
}

public extension RenderableNode where Self: Equatable {
    /// The same kind and, being the same type, an equal value.
    func isSame(as other: any RenderableNode) -> Bool {
        guard other.kind == kind, let other = other as? Self else { return false }
        return self == other
    }
}

/// A ``RenderableNode`` that draws itself on the terminal.
public protocol TerminalRenderableNode: RenderableNode {
    /// The node's natural size given the space available, in cells.
    func measure(available: Size) -> Size

    /// Draws the node into `frame`, the space the layout gave it.
    func render(into frame: inout Frame, resolver: any TokenResolver, context: DesignContext)
}

/// A terminal node that reacts to a key.
///
/// SwiftGUIKit has no focus engine: the app owns the key loop and decides which node has focus, as it does for the built-in
/// nodes. It finds the node with ``Node/customNode(id:)`` and hands it the key; the node answers with the action it chose.
public protocol TerminalInteractiveNode: TerminalRenderableNode {
    /// The action this node takes for `key`, or `nil` if the key does nothing here.
    func handle(_ key: Key) -> NodeAction?
}

/// The box that carries a ``RenderableNode`` inside ``Node/custom(_:)``.
///
/// It exists so that `Node` keeps its synthesised `Equatable`: an existential of a protocol is not `Equatable`, and a
/// hand-written `==` over every case is the kind of code that silently stops being right when a case is added.
public struct CustomNode: Sendable, Equatable {
    /// The wrapped node.
    public let value: any RenderableNode

    /// Wraps `value`.
    public init(_ value: any RenderableNode) {
        self.value = value
    }

    /// Equal when ``RenderableNode/isSame(as:)`` says so.
    public static func == (lhs: CustomNode, rhs: CustomNode) -> Bool {
        lhs.value.isSame(as: rhs.value)
    }

    /// What stands for the node where a surface has no special drawing for it, or `nil` if its fallback is itself custom (a
    /// bug the renderers answer by drawing nothing, rather than looping).
    public var fallbackNode: Node? {
        let node = value.fallback()
        if case .custom = node { return nil }
        return node
    }
}

public extension Node {
    /// A node the library does not define. `.custom(MyNode(...))` reads as the case it wraps.
    static func custom(_ value: any RenderableNode) -> Node {
        .custom(CustomNode(value))
    }
}

public extension Node {
    /// The custom node with this `id` in this scene, or `nil`.
    ///
    /// It walks the scene through stacks, padding and blocks, in document order, so with the same id twice the first wins. It does
    /// not look inside a custom node's ``RenderableNode/fallback()``, which is not part of the scene the app built. A custom
    /// node with no id is never found.
    func customNode(id wanted: String) -> (any RenderableNode)? {
        switch self {
        case .custom(let custom):
            return custom.value.id == wanted ? custom.value : nil
        case .stack(_, _, let children):
            for child in children {
                if let found = child.node.customNode(id: wanted) { return found }
            }
            return nil
        case .padding(_, let child), .block(_, _, _, _, let child):
            return child.customNode(id: wanted)
        // Every other case holds no node. They are listed, not defaulted, so a new container case is a compile error here
        // instead of a lookup that silently misses it.
        case .gauge, .progressBar, .sparkline, .barChart, .list, .checkbox, .radioGroup, .tree, .tabs, .menu, .table,
             .paragraph, .scrollbar, .dropdown, .textField, .textArea, .calendar, .spacer, .form:
            return nil
        }
    }
}
