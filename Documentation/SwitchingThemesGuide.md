# Switching themes

A theme is part of the `DesignContext`, and the context belongs to your app. **Switching themes is assigning `context.theme`.** The
resolvers read it on every call, so nothing else has to be told, and a frame drawn after the assignment is in the new theme.

## On the terminal

```swift
import DesignTokens
import SwiftCLIKit
import SwiftGUIKit

struct Model: Sendable {
    var context = DesignContext.terminalTruecolor
    var themes = ThemeCatalog()
}

enum Msg: Sendable { case nextTheme, previousTheme, quit }

/// A one-line app: "Hello" in the accent colour, and a key to step through the themes.
func themeApp() -> App<Model, Msg> {
    App(
        initialModel: Model(),
        update: { model, message in
            switch message {
            case .nextTheme:
                model.context.theme = try? model.themes.next(after: model.context.theme?.id ?? "swiss")
                return []
            case .previousTheme:
                model.context.theme = try? model.themes.previous(before: model.context.theme?.id ?? "swiss")
                return []
            case .quit: return [.quit]
            }
        },
        view: { model in
            { frame in
                CellRenderer(resolver: TerminalTokenResolver(), context: model.context)
                    .render(.paragraph(text: "Hello", alignment: .left, wrap: false, color: .accent), into: &frame)
            }
        },
        mapEvent: { event in
            guard case .key(.character(let c)) = event else { return nil }
            switch c {
            case "t": return .nextTheme
            case "p": return .previousTheme
            case "q": return .quit
            default: return nil
            }
        })
}
```

- `ThemeCatalog` lists the themes and steps through them. By default it is every theme DesignTokens ships (`Theme.all`: Swiss, House,
  Princeton, FT, Economist, four legacy themes, Console, System 7, Platinum and OpenStep), in that package's stable order.
- A context with no theme (the default) means "the resolver's own theme", so an app that never sets one behaves as before.
- A context stays small (a few words): it holds the theme behind a reference, because contexts are passed by value down the renderers.
- The app's model holds the context, as it holds any state; `update` changes it and `view` passes it to the renderer. The `App`
  runtime needs to know nothing about themes.

## On SwiftUI

SwiftUI views must be told when the theme changes, so `ObservableDesignContext` holds the context where they can observe it:

```swift
@State private var design = ObservableDesignContext()

var body: some View {
    SwiftUIRenderer(resolver: design.resolver).view(for: scene)
        .toolbar { Button("Next theme") { try? design.selectNext() } }
}
```

`resolver` is a cheap value for the theme in force; rebuild the renderer from it when the theme changes.

## What a theme changes

On the terminal: colours (every colour role), rule weights and glyphs, the title rule, and the display type register. A theme is one
value, so these cannot disagree. The accent and the other palette slots are the theme's own values, in dark or light and at the
context's colour depth. **A theme declared light-only, shown in a dark context, resolves to its own values** (DesignTokens: "a dark
context shows the theme on its own background"); nothing is inverted for you.

## Choosing and keeping a theme

- `catalog.theme(id:)` looks one up by exact id (`"Swiss"` is not `"swiss"`) and throws `ThemeSelectionError.unknownTheme` for an unknown
  one; `next(after:)` and `previous(before:)` wrap, and throw `ThemeSelectionError.emptyAvailableSet` for an empty catalog.
- A theme's `id` is a `String`: store it wherever your app keeps settings, and look it up on launch. The library keeps nothing for you.
- Offer a subset by giving the catalog the themes you want, in the order you want them cycled.

## Cost

Moving a full 200 x 60 terminal from one theme to another rewrites every cell and takes about 3 ms, writing about 12 KB (measured
by `ThemeRepaintMeasurementTests`). Only cells that change are written, so a switch that changes one colour on a mostly-unchanged screen
writes a few cells.

## What is not here

Window controls, menu and scroll-bar geometry and the surface recipes the pixel themes (System 7, Platinum, OpenStep) carry in
DesignTokens are not drawn by SwiftGUIKit in 3.0.0. Nothing in SwiftGUIKit draws chrome from them yet, and how a pixel recipe
reads in a 2:1 cell grid is unproven; adding them later is source-compatible. See ADR-003.

Requires DesignTokens 0.16.0 or later (tested at 0.16.0 and 0.18.0).

## Surface recipes and window controls

Some themes (System 7, Platinum, OpenStep, Water, Liquid Glass) describe how a panel, a button or a field looks in pixels. A terminal cannot
draw pixels, so `TerminalTokenResolver.surface(_:state:in:)` reduces a recipe to what a cell can show: a square or rounded corner, an
edge (single or heavy), a fill colour and an ink colour. `windowControls(in:)` says which controls the theme draws and on which side.
Both answer `nil` for a theme with no recipe, and for a resolver that does not implement them (the SwiftUI resolver does not yet). Nothing
in SwiftGUIKit draws chrome from them yet; `swift run swiftclikit-playground` has a "Surface recipes" demo that shows what each theme's
recipe comes to.
