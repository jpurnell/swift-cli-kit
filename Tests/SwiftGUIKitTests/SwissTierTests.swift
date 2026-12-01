// SwissTierTests.swift
// SwiftGUIKit
//
// The Swiss tier: rule weights, title rule and grid read from the Theme's Structure.

import Testing
import DesignTokens
@testable import SwiftGUIKit

@Suite("SwissTier")
struct SwissTierTests {

    let tier = SwissTier(theme: .swiss)

    @Test("Swiss rule weights are 1, 3 and 8 points")
    func ruleWeights() {
        #expect(tier.points(of: .hairline) == 1)
        #expect(tier.points(of: .section) == 3)
        #expect(tier.points(of: .page) == 8)
    }

    @Test("rule weights agree with the package's Rule constants")
    func ruleDrift() {
        #expect(Int(tier.points(of: .hairline)) == Rule.hairline.points)
        #expect(Int(tier.points(of: .section)) == Rule.section.points)
        #expect(Int(tier.points(of: .page)) == Rule.page.points)
    }

    @Test("the title rule sits above the title, 3 pt, ink, 8 pt gap")
    func titleRule() {
        let rule = tier.titleRule
        #expect(rule?.placement == .aboveTitle)
        #expect(rule?.weight == .section)
        #expect(rule?.points == 3)
        #expect(rule?.colour == .label)
        #expect(rule?.gapPoints == 8)
        #expect(rule?.inset == 0)
    }

    @Test("a theme with no title rule has none")
    func noTitleRule() {
        var theme = Theme.swiss
        theme.structure.rules.title.position = .none
        theme.structure.rules.title.weight = 0
        #expect(SwissTier(theme: theme).titleRule == nil)
    }

    @Test("a heavy 8 pt title rule snaps to the page weight")
    func nearestWeight() {
        #expect(SwissTier.nearestWeight(forPoints: 1) == .hairline)
        #expect(SwissTier.nearestWeight(forPoints: 1.9) == .hairline)
        #expect(SwissTier.nearestWeight(forPoints: 3) == .section)
        #expect(SwissTier.nearestWeight(forPoints: 6) == .page)
        #expect(SwissTier.nearestWeight(forPoints: 8) == .page)
    }

    @Test("grid is 12 columns, 16 pt gutter, 4 pt base, square containers, 4 pt controls")
    func grid() {
        let g = tier.grid
        #expect(g.columns == 12)
        #expect(g.gutter == 16)
        #expect(g.baseUnit == 4)
        #expect(g.containerRadius == 0)
        #expect(g.controlRadius == 4)
        #expect(g.label == Grid.label)
        #expect(g.reading == Grid.reading)
        #expect(g.wide == Grid.wide)
    }

    @Test("every package colour role maps to its SwiftGUIKit role")
    func roleMapping() {
        let expected: [String: GUIColorRole] = [
            "ink": .label, "secondaryInk": .secondaryLabel, "background": .background,
            "surface": .secondaryBackground, "rule": .separator, "accent": .accent, "onAccent": .onAccent,
            "link": .link, "positive": .success, "negative": .destructive, "warning": .warning, "muted": .mark,
        ]
        #expect(Set(ColorRole.allCases.map(\.rawValue)) == Set(expected.keys))
        for (name, role) in expected {
            #expect(GUIColorRole(themeRoleName: name) == role, "\(name)")
        }
        #expect(GUIColorRole(themeRoleName: "nonsense") == nil)
    }
}
