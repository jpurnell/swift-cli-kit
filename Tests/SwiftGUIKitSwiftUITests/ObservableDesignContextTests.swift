// ObservableDesignContextTests.swift
// SwiftGUIKitSwiftUI
// The SwiftUI side of switching themes (RED first): a main-actor, observable holder for the DesignContext, so views update when
// the theme changes. Design: project/plans/proposals/2026-11-26_DesignTokensAdoption_LiveThemes.md §3 layer C.

#if canImport(SwiftUI)
import Testing
import Foundation
import Observation
import DesignTokens
import SwiftGUIKit
@testable import SwiftGUIKitSwiftUI

/// A flag a `@Sendable` observation callback can set.
// Justification: `fired` is never touched outside `lock`, so the mutable state cannot be raced.
private final class Flag: @unchecked Sendable {
    private let lock = NSLock()
    private var fired = false
    var isSet: Bool { lock.lock(); defer { lock.unlock() }; return fired }
    func set() { lock.lock(); defer { lock.unlock() }; fired = true }
}

@MainActor
@Suite("ObservableDesignContext")
struct ObservableDesignContextTests {

    @Test("it starts on Swiss, the resolver's own theme, with no theme in the context")
    func starts() {
        let holder = ObservableDesignContext()
        #expect(holder.context.theme == nil)
        #expect(holder.currentTheme == .swiss)
        #expect(holder.resolver.theme == .swiss)
        #expect(holder.context.surface == .swiftUI)
    }

    @Test("selecting a theme by id puts it in the context and in the resolver")
    func selectByID() throws {
        let holder = ObservableDesignContext()
        try holder.select(themeID: "platinum")
        #expect(holder.context.theme == .platinum)
        #expect(holder.currentTheme == .platinum)
        #expect(holder.resolver.theme == .platinum)
    }

    @Test("next and previous step through the catalog from the current theme, wrapping")
    func cycling() throws {
        let holder = ObservableDesignContext()
        let ids = Theme.all.map(\.id)
        try holder.selectNext()
        #expect(holder.currentTheme.id == ids[1])
        try holder.selectPrevious()
        #expect(holder.currentTheme.id == ids[0])
        try holder.selectPrevious()
        #expect(holder.currentTheme.id == ids[ids.count - 1])   // wraps to the last
        try holder.selectNext()
        #expect(holder.currentTheme.id == ids[0])               // and back to the first
    }

    @Test("an unknown id throws and leaves the context as it was")
    func unknown() {
        let holder = ObservableDesignContext()
        #expect(throws: ThemeSelectionError.unknownTheme("nope")) { try holder.select(themeID: "nope") }
        #expect(holder.context.theme == nil)
    }

    @Test("a holder over a chosen subset cycles within it")
    func subset() throws {
        let holder = ObservableDesignContext(themes: ThemeCatalog(available: [.swiss, .console]))
        try holder.selectNext()
        #expect(holder.currentTheme == .console)
        try holder.selectNext()
        #expect(holder.currentTheme == .swiss)
    }

    @Test("a view reading the context is told when the theme changes")
    func observation() throws {
        let holder = ObservableDesignContext()
        let flag = Flag()
        withObservationTracking({ _ = holder.context }, onChange: { flag.set() })
        #expect(!flag.isSet)
        try holder.select(themeID: "house")
        #expect(flag.isSet)
    }

    @Test("the renderer built from the holder's resolver uses the selected theme")
    func rendererFollows() throws {
        let holder = ObservableDesignContext()
        try holder.select(themeID: "console")
        let renderer = SwiftUIRenderer(resolver: holder.resolver)
        #expect(renderer.resolver.theme == .console)
    }

    @Test("a context handed in is kept, theme and all")
    func keepsContext() {
        let holder = ObservableDesignContext(context: DesignContext(appearance: .light, surface: .swiftUI).with(theme: .house))
        #expect(holder.currentTheme == .house)
        #expect(holder.context.appearance == .light)
    }
}
#endif
