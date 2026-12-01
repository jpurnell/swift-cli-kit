// ThemeCatalogTests.swift
// SwiftGUIKit
// The list of themes an app can switch between (RED first). Design: project/plans/proposals/2026-11-26_DesignTokensAdoption_LiveThemes.md §4.

import Testing
import DesignTokens
@testable import SwiftGUIKit

@Suite("ThemeCatalog")
struct ThemeCatalogTests {

    private let all = ThemeCatalog()

    @Test("by default it lists every theme DesignTokens ships, in DesignTokens' own order")
    func defaultsToEveryTheme() {
        #expect(all.available == Theme.all)
        #expect(Set(all.available.map(\.id)).count == all.available.count)
    }

    @Test("an exact id finds its theme, for every theme there is")
    func findsEachTheme() throws {
        for theme in Theme.all {
            #expect(try all.theme(id: theme.id) == theme)
        }
    }

    @Test("an unknown id throws, and ids are case-sensitive")
    func unknownID() {
        #expect(throws: ThemeSelectionError.unknownTheme("nope")) { try all.theme(id: "nope") }
        #expect(throws: ThemeSelectionError.unknownTheme("Swiss")) { try all.theme(id: "Swiss") }
        #expect(throws: ThemeSelectionError.unknownTheme("")) { try all.theme(id: "") }
    }

    @Test("next goes down the list and wraps from the last to the first")
    func nextWraps() throws {
        let ids = all.available.map(\.id)
        for (index, id) in ids.enumerated() {
            let expected = ids[(index + 1) % ids.count]
            #expect(try all.next(after: id).id == expected)
        }
    }

    @Test("previous goes up the list and wraps from the first to the last")
    func previousWraps() throws {
        let ids = all.available.map(\.id)
        for (index, id) in ids.enumerated() {
            let expected = ids[(index + ids.count - 1) % ids.count]
            #expect(try all.previous(before: id).id == expected)
        }
    }

    @Test("next and previous undo each other")
    func roundTrip() throws {
        for theme in all.available {
            #expect(try all.previous(before: all.next(after: theme.id).id).id == theme.id)
        }
    }

    @Test("next and previous throw for an id that is not in the list")
    func nextUnknown() {
        #expect(throws: ThemeSelectionError.unknownTheme("nope")) { try all.next(after: "nope") }
        #expect(throws: ThemeSelectionError.unknownTheme("nope")) { try all.previous(before: "nope") }
    }

    @Test("an empty catalog throws instead of indexing")
    func empty() {
        let none = ThemeCatalog(available: [])
        #expect(throws: ThemeSelectionError.emptyAvailableSet) { try none.next(after: "swiss") }
        #expect(throws: ThemeSelectionError.emptyAvailableSet) { try none.previous(before: "swiss") }
        #expect(throws: ThemeSelectionError.unknownTheme("swiss")) { try none.theme(id: "swiss") }
    }

    @Test("a catalog of one is its own next and previous")
    func single() throws {
        let one = ThemeCatalog(available: [.swiss])
        #expect(try one.next(after: "swiss") == .swiss)
        #expect(try one.previous(before: "swiss") == .swiss)
    }

    @Test("a chosen subset keeps the order it was given, which is the cycle order")
    func subset() throws {
        let some = ThemeCatalog(available: [.platinum, .swiss, .console])
        #expect(try some.next(after: "platinum").id == "swiss")
        #expect(try some.next(after: "swiss").id == "console")
        #expect(try some.next(after: "console").id == "platinum")
    }

    @Test("catalogs with the same themes are equal")
    func equality() {
        #expect(ThemeCatalog() == ThemeCatalog(available: Theme.all))
        #expect(ThemeCatalog(available: [.swiss]) != ThemeCatalog(available: [.house]))
    }
}
