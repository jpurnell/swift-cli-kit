// RenderableNode+SwiftUI.swift
// SwiftGUIKitSwiftUI
//
// The SwiftUI refinement of `RenderableNode`: a custom node that draws itself as a view. A node without it is drawn through
// `fallback()`. Design: project/plans/proposals/2026-11-28_NodeCustom.md.

#if canImport(SwiftUI)
import SwiftUI
import SwiftGUIKit

/// A ``RenderableNode`` that draws itself as a SwiftUI view.
public protocol SwiftUIRenderableNode: RenderableNode {
    /// The node's view.
    ///
    /// - Parameters:
    ///   - resolver: The renderer's token resolver, so the view takes its colours and type from the same place the built-in nodes do.
    ///   - onAction: Where the node reports what the person did, as ``NodeAction/custom(id:name:value:)`` or an existing case.
    func view(resolver: AppleTokenResolver, onAction: @escaping @Sendable (NodeAction) -> Void) -> AnyView
}
#endif
