// SwissTier.swift
// SwiftGUIKit
//
// The Swiss tier: rule weights, the title rule and the grid, read from a `Theme`'s `Structure`. It is the
// rules/grid/display register on top of the colour resolvers, and it is surface-neutral: each resolver decides
// how a weight is drawn (a glyph in a terminal, points in SwiftUI).
//
// Foundation-only apart from DesignTokens: expected to build on Linux, untested.

import DesignTokens

/// A rule's thickness as a semantic role. The names and the 1, 3 and 8 pt Swiss values match the package's
/// `Rule` constants.
public enum RuleWeight: Sendable, Hashable, CaseIterable {
    /// The finest rule: gridlines, row dividers (Swiss 1 pt).
    case hairline
    /// A section rule and the title rule (Swiss 3 pt).
    case section
    /// A page rule (Swiss 8 pt).
    case page
}

/// Where the title rule is drawn relative to the title.
public enum TitleRulePlacement: Sendable, Hashable {
    /// Above the title (Swiss).
    case aboveTitle
    /// Between the title block and the plot.
    case belowTitle
}

/// The heavy rule that sets a title off, resolved from the theme.
public struct TitleRuleSpec: Sendable, Equatable {
    /// Where the rule is drawn.
    public var placement: TitleRulePlacement
    /// The nearest semantic weight to ``points``.
    public var weight: RuleWeight
    /// The theme's exact weight in points.
    public var points: Double
    /// The colour role the rule is drawn in.
    public var colour: GUIColorRole
    /// Inset from each edge, in points.
    public var inset: Double
    /// Space between the rule and the title, in points (the theme's title gap when it gives none).
    public var gapPoints: Double

    /// Creates a title rule spec.
    public init(placement: TitleRulePlacement, weight: RuleWeight, points: Double, colour: GUIColorRole,
                inset: Double, gapPoints: Double) {
        self.placement = placement
        self.weight = weight
        self.points = points
        self.colour = colour
        self.inset = inset
        self.gapPoints = gapPoints
    }
}

/// The layout grid and radii, with the named column spans.
public struct GridSpec: Sendable, Equatable {
    /// The number of columns.
    public var columns: Int
    /// The gutter between columns, in points.
    public var gutter: Double
    /// The base unit every spacing is a multiple of, in points.
    public var baseUnit: Double
    /// The corner radius of containers (Swiss 0: square).
    public var containerRadius: Double
    /// The corner radius of controls the kit draws itself (Swiss 4 pt).
    public var controlRadius: Double
    /// The label span of columns.
    public var label: ClosedRange<Int>
    /// The reading span of columns.
    public var reading: ClosedRange<Int>
    /// The wide span of columns.
    public var wide: ClosedRange<Int>

    /// Creates a grid spec.
    public init(columns: Int, gutter: Double, baseUnit: Double, containerRadius: Double, controlRadius: Double,
                label: ClosedRange<Int>, reading: ClosedRange<Int>, wide: ClosedRange<Int>) {
        self.columns = columns
        self.gutter = gutter
        self.baseUnit = baseUnit
        self.containerRadius = containerRadius
        self.controlRadius = controlRadius
        self.label = label
        self.reading = reading
        self.wide = wide
    }
}

/// The Swiss tier of a theme: rule weights, the title rule and the grid.
public struct SwissTier: Sendable {
    /// The theme the tier reads.
    public let theme: Theme

    /// Creates the tier for a theme.
    public init(theme: Theme) {
        self.theme = theme
    }

    /// The thickness of a rule weight in points, from the theme's rule spec (Swiss 1, 3, 8).
    public func points(of weight: RuleWeight) -> Double {
        switch weight {
        case .hairline: theme.structure.rules.hairline
        case .section: theme.structure.rules.section
        case .page: theme.structure.rules.page
        }
    }

    /// The title rule, or `nil` when the theme draws none.
    public var titleRule: TitleRuleSpec? {
        let rule = theme.structure.rules.title
        guard rule.weight > 0 else { return nil }
        let placement: TitleRulePlacement
        switch rule.position.rawValue {
        case "aboveTitle": placement = .aboveTitle
        case "belowTitle": placement = .belowTitle
        default: return nil
        }
        return TitleRuleSpec(
            placement: placement,
            weight: Self.nearestWeight(forPoints: rule.weight),
            points: rule.weight,
            colour: GUIColorRole(themeRoleName: rule.colour.rawValue) ?? .label,
            inset: rule.inset,
            gapPoints: rule.gapAfter ?? theme.structure.layout.gaps.title)
    }

    /// The grid and radii, from the theme's layout and the package's named spans.
    public var grid: GridSpec {
        let layout = theme.structure.layout
        return GridSpec(columns: layout.columns, gutter: layout.gutter, baseUnit: layout.baseUnit,
                        containerRadius: layout.containerRadius, controlRadius: layout.controlRadius,
                        label: Grid.label, reading: Grid.reading, wide: Grid.wide)
    }

    /// The semantic weight whose Swiss thickness is nearest to a point value; ties go to the heavier weight.
    ///
    /// - Parameter points: A rule thickness in points.
    public static func nearestWeight(forPoints points: Double) -> RuleWeight {
        let candidates: [(RuleWeight, Double)] = [(.hairline, 1), (.section, 3), (.page, 8)]
        var best = RuleWeight.hairline
        var bestDistance = Double.infinity
        for (weight, nominal) in candidates {
            let distance = abs(points - nominal)
            if distance <= bestDistance {
                best = weight
                bestDistance = distance
            }
        }
        return best
    }
}

extension GUIColorRole {
    /// Maps a package colour role, by its raw name, to the SwiftGUIKit role. The package's `ink`, `rule`,
    /// `positive`, `negative` and `muted` are this kit's `label`, `separator`, `success`, `destructive` and
    /// `mark`. Names, not the type: the package's role set is a different vocabulary from this kit's.
    init?(themeRoleName: String) {
        switch themeRoleName {
        case "ink": self = .label
        case "secondaryInk": self = .secondaryLabel
        case "background": self = .background
        case "surface": self = .secondaryBackground
        case "rule": self = .separator
        case "accent": self = .accent
        case "onAccent": self = .onAccent
        case "link": self = .link
        case "positive": self = .success
        case "negative": self = .destructive
        case "warning": self = .warning
        case "muted": self = .mark
        default: return nil
        }
    }
}
