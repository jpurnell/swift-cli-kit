# SwiftGUIKit

**One scene, many surfaces** — describe a UI once as a semantic scene graph and
render it to a terminal *and* to native SwiftUI, with Apple's HIG as the baseline.

SwiftGUIKit extends [SwiftCLIKit](../README.md) from a terminal toolkit into a
cross-surface UI kit.

---

## The idea

You build a value — a `Node` — that describes *what* a UI is (a gauge, a table, a
bordered block of fields) in terms of **design tokens**, never literal colors,
characters, or pixel sizes. A *renderer* then interprets that value for a
specific surface:

| Renderer | Product | Draws to |
|----------|---------|----------|
| `CellRenderer` | `SwiftGUIKit` | a terminal `Frame` (via SwiftCLIKit) |
| `SwiftUIRenderer` | `SwiftGUIKitSwiftUI` | native SwiftUI views |

Because the scene graph is a pure `Equatable`, `Sendable` value, one description
drives every surface. Adding a *surface* is cheap — you write one renderer. That
is the library's thesis: the expression-problem trade is made deliberately in
favor of cheap surfaces over cheap widgets.

---

## Quick start

```swift
import SwiftGUIKit

// 1. Describe the UI once, in tokens.
let scene: Node = .vstack([
    Paragraph(text: "Build health").node(color: .accent),
    Gauge(ratio: 0.82, label: "82%").node(),
    Block(title: "Checks").node(child: .vstack([
        Checkbox(label: "safety",    isChecked: true).node(id: "safety"),
        Checkbox(label: "recursion", isChecked: true).node(id: "recursion"),
    ])),
])
```

Render it to a terminal frame:

```swift
import SwiftCLIKit

var frame = Frame(buffer: CellBuffer(width: 40, height: 12),
                  rect: Rect(x: 0, y: 0, width: 40, height: 12))
let renderer = CellRenderer(resolver: TerminalTokenResolver(theme: .dark),
                            context: .terminalTruecolor)
renderer.render(scene, into: &frame)
```

…or render the **same** scene to native SwiftUI, handling interaction:

```swift
import SwiftGUIKitSwiftUI   // #if canImport(SwiftUI)

let view = SwiftUIRenderer().view(for: scene) { action in
    switch action {
    case let .toggled(id, on):      model.setCheck(id, on)
    case let .selected(id, index):  model.select(id, index)
    default:                        break
    }
}
```

---

## The token system — HIG by deference

A `TokenResolver` maps semantic roles (`GUIColorRole.accent`, `GUITypeRole.heading`,
`SpaceToken.m`) to concrete values for a surface, reading a `DesignContext`
(appearance, density, glyph capability, color depth, surface kind).

The Apple resolver resolves *by deference*:

| Role | Resolves to |
|------|-------------|
| `GUIColorRole.accent` | `.orange` (system orange; not the person's own system accent) |
| `GUIColorRole.destructive` / `.success` / `.warning` | `.red` / `.green` / `.yellow` |
| `GUITypeRole.body` / `.heading` / `.title` | `.body` / `.headline` / `.largeTitle` (Dynamic Type) |
| symbols | SF Symbols |
| spacing | the system metrics |

Because it returns the system's *own* semantic values, native output **cannot
drift below the HIG** — the baseline is inherited, not reimplemented. The terminal
resolver (`TerminalTokenResolver`) maps the same roles to ANSI styles and box
characters, with an ASCII "mono floor" for the poorest terminals.

### One accent for every surface

The accent is a design-system decision, not each resolver's: Apple system orange, for rules,
large type and labelled marks (not small text). It is held once in the private
[`DesignTokens`](https://github.com/jpurnell/DesignTokens) package, which `SwiftGUIKit` depends
on.

- **Terminal:** `.accent` is `ColorToken.accent` as truecolor (`#FF9230` in a dark context,
  `#FF8D28` in a light one), then degraded to the context's colour depth: 256-colour `209` / `208`,
  16-colour yellow, and bold-on-default on the mono floor. High-contrast and system appearances
  resolve as dark. `TerminalTheme.primary` no longer decides the accent; every other role still comes from
  the DesignTokens `Theme`.
- **Apple platforms:** the resolver defers to the system, so `.accent` is `Color.orange`. It does
  not detect a custom system accent: how to tell macOS's "multicolor" setting from an explicit
  blue is unverified.
- A test compares the terminal accent with the `DesignTokens` value, so drift fails the build.

---

## Interaction — TEA, not closures

Interactive nodes carry a stable `id`. A renderer wires its controls to emit a
`NodeAction` — a *value*, not a closure baked into the tree:

| Action | Emitted by |
|--------|-----------|
| `.toggled(id:_:)` | checkbox |
| `.selected(id:_:)` | radio group, tabs, dropdown, menu, list, table |
| `.nodeSelected(id:_:)` | tree (selection is by node identity, not row index) |
| `.textChanged(id:_:)` | text field, text area, form field |
| `.submitted(id:)` | text field / form field on Enter |

Your app handles the action to update its model and re-derive the scene —
Model → View → Action, Elm-style. Because actions are values, `Node` stays a plain
`Equatable` tree with no per-app `Message` generic.

---

## Building a scene

Every SwiftCLIKit widget projects into a `Node` via a `.node()` method
(`Gauge(…).node()`, `Table(…).node()`, `Tree(…).node(id:)`), resolving away
generics and render closures at the **projection boundary** so the scene graph
stays monomorphic and `Equatable`.

Containers compose them:

- `Node.vstack(_:)` / `Node.hstack(_:)` — axis stacks
- `Node.padding(_:child:)` — inset by a spacing token
- `Block(…).node(child:)` — a bordered, titled container
- `Node.stack(axis:spacing:children:)` — the general form, with per-child
  `SizeConstraint`: `.fixed(n)`, `.flex(weight)`, or `.fit` (size to measured
  intrinsic content)

### The node catalog

**Indicators** gauge · progressBar · sparkline · barChart ·
**Collections** list · table · tree · menu ·
**Selection** radioGroup · tabs · dropdown · checkbox ·
**Text** paragraph · textField · textArea ·
**Composite** form · calendar ·
**Containers** stack · spacer · padding · block

Every node renders on both surfaces; every interactive node dispatches a
`NodeAction`.

---

## Adding a node of your own

`Node` is closed: new built-in cases arrive only in a major version (ADR-001). When a package needs a node the library does not define, it
conforms to `RenderableNode` and uses `Node.custom`. The one thing every custom node must supply is `fallback()`, a tree of standard
nodes, so it draws on every surface. A surface can do better by adopting its own refinement.

```swift
import SwiftCLIKit
import SwiftGUIKit

/// A short label in brackets, such as `[OK]`, that reacts to Enter.
struct Badge: TerminalInteractiveNode, Equatable {
    let text: String

    var kind: String { "badge" }
    var id: String? { "badge" }          // interactive: the app finds it by this

    // Required: what every surface draws if it has nothing better.
    func fallback() -> Node {
        .paragraph(text: "[\(text)]", alignment: .left, wrap: false, color: .accent)
    }

    // Optional, for the terminal: size and draw it yourself.
    func measure(available: Size) -> Size { Size(width: min(text.count + 2, available.width), height: 1) }
    func render(into frame: inout Frame, resolver: any TokenResolver, context: DesignContext) {
        let accent = resolver.color(.accent, in: context)
        frame.writeText("[\(text)]", x: 0, y: 0, fg: accent.color, attributes: accent.attributes)
    }

    // Optional, for the terminal: react to a key.
    func handle(_ key: Key) -> NodeAction? {
        key == .enter ? .custom(id: "badge", name: "pressed", value: text) : nil
    }
}

let scene = Node.stack(axis: .vertical, spacing: .xs, children: [
    StackChild(.custom(Badge(text: "OK")), size: .fixed(1)),
])
```

- **Equality.** A node that is `Equatable` is compared by value (same type, equal fields). One that is not is never the same as another,
  so it is always redrawn.
- **Interaction, the way built-in nodes work.** SwiftGUIKit has no focus engine: your app owns the key loop and decides which node has
  focus. It finds the node and hands it the key:

  ```swift
  if let badge = scene.customNode(id: "badge") as? any TerminalInteractiveNode,
     let action = badge.handle(.enter) {
      // action == .custom(id: "badge", name: "pressed", value: "OK"): update your model and re-derive the scene.
  }
  ```

  `customNode(id:)` walks the scene (through stacks, padding and blocks; the first match in document order wins) and does not look
  inside a node's `fallback()`.
- **SwiftUI.** Adopt `SwiftUIRenderableNode` in `SwiftGUIKitSwiftUI` and return a view; it receives the renderer's token resolver and
  the app's `onAction`, where it reports what the person did as `NodeAction.custom(id:name:value:)` or an existing case. A node without it
  is drawn through its fallback.
- **Mistakes the renderer survives.** A `fallback()` that is itself `.custom` draws nothing and measures zero, so it cannot loop.
  Keep `fallback()` cheap: a renderer may call it every frame.

## Requirements

- Swift 6.2+ (the manifest's floor)
- Terminal surface: macOS 14+ or Linux (`DesignTokens` is Foundation-only and expected to build on Linux, untested)
- `SwiftGUIKit` depends on the public `DesignTokens` package (fetched over HTTPS; no credentials needed)
- SwiftUI surface (`SwiftGUIKitSwiftUI`): any Apple platform with SwiftUI

## Installation

```swift
dependencies: [
    .package(path: "../SwiftCLIKit"),
],
targets: [
    .target(name: "MyApp", dependencies: [
        .product(name: "SwiftGUIKit", package: "SwiftCLIKit"),
        // Apple platforms only:
        .product(name: "SwiftGUIKitSwiftUI", package: "SwiftCLIKit"),
    ]),
]
```
