// ThemeCatalog.swift
// SwiftGUIKit
//
// The themes an app can switch between, and how to step through them. A pure value: switching is the app assigning
// `DesignContext.theme`, so nothing here holds state. Design: project/plans/proposals/2026-11-26_DesignTokensAdoption_LiveThemes.md.

import DesignTokens

/// Why a theme could not be chosen.
public enum ThemeSelectionError: Error, Sendable, Equatable {
    /// No theme in the catalog has this id. Ids are exact: `"Swiss"` is not `"swiss"`.
    case unknownTheme(String)
    /// The catalog lists no themes, so there is nothing to step to.
    case emptyAvailableSet
}

/// The themes an app offers, in the order they are cycled.
///
/// By default it is every theme DesignTokens ships (``DesignTokens/Theme/all``), in that package's stable order.
///
/// ```swift
/// var context = DesignContext()
/// let themes = ThemeCatalog()
/// // In update, on the "t" key:
/// context.theme = try? themes.next(after: context.theme?.id ?? "swiss")
/// ```
///
/// Persisting the choice is the app's: ``DesignTokens/Theme/id`` is a `String`.
public struct ThemeCatalog: Sendable, Equatable {
    /// The themes, in cycle order.
    public let available: [Theme]

    /// Creates a catalog. The default is every theme DesignTokens ships.
    public init(available: [Theme] = Theme.all) {
        self.available = available
    }

    /// The theme with this exact id.
    /// - Throws: ``ThemeSelectionError/unknownTheme(_:)`` if the catalog has none.
    public func theme(id: String) throws(ThemeSelectionError) -> Theme {
        guard let theme = available.first(where: { $0.id == id }) else { throw .unknownTheme(id) }
        return theme
    }

    /// The theme after `id`, wrapping from the last to the first.
    /// - Throws: ``ThemeSelectionError/emptyAvailableSet`` for an empty catalog, ``ThemeSelectionError/unknownTheme(_:)`` for an id
    ///   that is not in it.
    public func next(after id: String) throws(ThemeSelectionError) -> Theme {
        let index = try indexOf(id)
        return available[(index + 1) % available.count]
    }

    /// The theme before `id`, wrapping from the first to the last.
    /// - Throws: ``ThemeSelectionError/emptyAvailableSet`` for an empty catalog, ``ThemeSelectionError/unknownTheme(_:)`` for an id
    ///   that is not in it.
    public func previous(before id: String) throws(ThemeSelectionError) -> Theme {
        let index = try indexOf(id)
        return available[(index + available.count - 1) % available.count]
    }

    private func indexOf(_ id: String) throws(ThemeSelectionError) -> Int {
        guard !available.isEmpty else { throw .emptyAvailableSet }
        guard let index = available.firstIndex(where: { $0.id == id }) else { throw .unknownTheme(id) }
        return index
    }
}
