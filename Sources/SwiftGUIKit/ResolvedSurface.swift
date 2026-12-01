// ResolvedSurface.swift
// SwiftGUIKit
//
// What a theme's surface recipe comes to on a surface that cannot draw pixels: the terminal's cell-level approximation. Toolkit-neutral
// values, so another resolver can fill them in its own way. Design: 2026-11-26_DesignTokensAdoption_LiveThemes.md, "Layer B".

import SwiftCLIKit
import DesignTokens

/// A theme's recipe for a role and state, reduced to what a character cell can show.
public struct ResolvedSurface: Sendable, Equatable {
    /// Whether the corners are square or rounded.
    public enum Corner: Sendable, Equatable {
        /// A zero radius.
        case square
        /// Any other radius: a rounded border glyph set where there is one.
        case rounded
    }

    /// How heavy an edge stripe is.
    public enum EdgeWeight: Sendable, Equatable {
        /// A stripe under two points wide.
        case single
        /// A stripe two points wide or more.
        case heavy
    }

    /// One edge of the surface.
    public struct Edge: Sendable, Equatable {
        /// The edge's colour.
        public var color: Color
        /// The edge's weight.
        public var weight: EdgeWeight

        /// Creates an edge.
        public init(color: Color, weight: EdgeWeight) {
            self.color = color
            self.weight = weight
        }
    }

    /// The corners.
    public var corner: Corner
    /// The edge, or `nil` for a surface with no stripes.
    public var edge: Edge?
    /// The fill, or `nil` for none (and always on the mono floor).
    public var fill: Color?
    /// The colour of text drawn on the surface.
    public var ink: Color

    /// Creates a resolved surface.
    public init(corner: Corner, edge: Edge?, fill: Color?, ink: Color) {
        self.corner = corner
        self.edge = edge
        self.fill = fill
        self.ink = ink
    }
}

/// Which window controls a theme draws, and on which side of the title bar.
public struct ResolvedWindowControls: Sendable, Equatable {
    /// The controls before the title, in order.
    public var leading: [WindowControl]
    /// The controls after the title, in order.
    public var trailing: [WindowControl]

    /// Creates the controls.
    public init(leading: [WindowControl], trailing: [WindowControl]) {
        self.leading = leading
        self.trailing = trailing
    }
}
