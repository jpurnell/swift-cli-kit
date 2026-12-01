// ObservableDesignContext.swift
// SwiftGUIKitSwiftUI
//
// The SwiftUI side of switching themes: the DesignContext, held where views can observe it. The terminal needs nothing like this
// (its app's model holds the context); SwiftUI views need to be told when it changes. Design:
// project/plans/proposals/2026-11-26_DesignTokensAdoption_LiveThemes.md.

#if canImport(SwiftUI)
import Observation
import DesignTokens
import SwiftGUIKit

/// A ``DesignContext`` that SwiftUI views observe, with the theme catalog and the resolver for the theme in force.
///
/// A view reads ``context`` or ``resolver``; selecting a theme changes ``context``, so every view that read it is updated.
///
/// ```swift
/// let design = ObservableDesignContext()
/// _ = try? design.selectNext()          // the theme changes; every view that read `design.context` updates
/// let resolver = design.resolver        // what `SwiftUIRenderer(resolver:)` takes
/// ```
@MainActor
@Observable
public final class ObservableDesignContext {
    /// The context. Assigning to it, or selecting a theme, notifies observers.
    public var context: DesignContext

    /// The themes that can be selected, in cycle order.
    public let themes: ThemeCatalog

    /// Creates a holder.
    /// - Parameters:
    ///   - context: The starting context; by default a SwiftUI surface with no theme of its own, which means Swiss.
    ///   - themes: The themes to cycle through; by default every theme DesignTokens ships.
    public init(context: DesignContext = DesignContext(surface: .swiftUI), themes: ThemeCatalog = ThemeCatalog()) {
        self.context = context
        self.themes = themes
    }

    /// The theme in force: the context's, or Swiss (the resolver's own default) when it has none.
    public var currentTheme: Theme { context.theme ?? .swiss }

    /// A resolver for the theme in force. Build a renderer from it, and rebuild it when the theme changes: it is a cheap value.
    public var resolver: AppleTokenResolver { AppleTokenResolver(theme: currentTheme) }

    /// Makes the theme with this id the one in force.
    /// - Throws: ``ThemeSelectionError/unknownTheme(_:)`` if the catalog has none; the context is unchanged.
    public func select(themeID: String) throws(ThemeSelectionError) {
        context.theme = try themes.theme(id: themeID)
    }

    /// Switches to the theme after the current one in the catalog, wrapping.
    /// - Throws: ``ThemeSelectionError`` if the catalog is empty or does not contain the current theme.
    public func selectNext() throws(ThemeSelectionError) {
        context.theme = try themes.next(after: currentTheme.id)
    }

    /// Switches to the theme before the current one in the catalog, wrapping.
    /// - Throws: ``ThemeSelectionError`` if the catalog is empty or does not contain the current theme.
    public func selectPrevious() throws(ThemeSelectionError) {
        context.theme = try themes.previous(before: currentTheme.id)
    }
}
#endif
