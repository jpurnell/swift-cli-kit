# Migrating to SwiftCLIKit 3.0

3.0 is a major release because a few names changed and four enums gained a case. Most code needs a rename and, if it has an
exhaustive `switch`, one more line. The full ledger, checked against `swift package diagnose-api-breaking-changes v2.8.0`, is
`project/plans/proposals/2026-11-26_3.0.0_Scope.md` §5.

## 1. Rename three types

| 2.x | 3.0 | Module |
|---|---|---|
| `Theme` | `TerminalTheme` | SwiftCLIKit |
| `ColorRole` | `GUIColorRole` | SwiftGUIKit |
| `TypeRole` | `GUITypeRole` | SwiftGUIKit |

The old names clashed with the `Theme` in DesignTokens, which SwiftGUIKit now builds on. A search-and-replace on whole words is
enough; the cases and their meanings are unchanged. (88 of the 97 breakages `diagnose-api-breaking-changes` reports are this rename
showing through every `Node` case that takes a colour.)

## 2. Add the new cases to an exhaustive `switch`

A package built from source has no library evolution, so a `switch` over one of these enums that has no `default` stops compiling
until it handles the new case.

| Enum | New case | What it is |
|---|---|---|
| `Event` | `.terminalColors(TerminalColors)` | the terminal's colours, learned when the app starts or reported on change ([TerminalColorsGuide](TerminalColorsGuide.md)) |
| `Node` | `.custom(CustomNode)` | a node a package supplies ([SwiftGUIKit](SwiftGUIKit.md), "Adding a node of your own") |
| `NodeAction` | `.custom(id:name:value:)` | an action a custom node emits |
| `GUIColorRole` | `.onAccent`, `.link`, `.mark` | roles DesignTokens added |
| `GUITypeRole` | `.display` | likewise |

A `switch` that already ends in `default:` needs nothing. In a renderer, `.custom` is drawn through its `fallback()` if you have no
special drawing for it, so handling it can be one line: `case .custom(let box): render(box.value.fallback())`.

## 3. `TerminalTokenResolver(theme:)` takes a DesignTokens theme

```swift
// 2.x
let resolver = TerminalTokenResolver(theme: myTerminalTheme)
// 3.0
let resolver = TerminalTokenResolver(theme: .swiss)    // a DesignTokens.Theme
```

A theme now also lives in `DesignContext` and can change while the app runs ([SwitchingThemesGuide](SwitchingThemesGuide.md)).

## 4. Raise DesignTokens

`SwiftGUIKit` and `SwiftGUIKitSwiftUI` need DesignTokens **0.29.1** or later since 3.0.2 (0.16.0 in 3.0.0, 0.6.0 before). 0.14.0 and earlier do not build on Linux,
and 0.15.0 moved a file SwiftCLIKit does not use into a separate target. A package that pins DesignTokens lower must raise its pin.

## 5. What looks removed but still compiles

`diagnose-api-breaking-changes` reports these as *removed* or *renamed* because each gained parameters with defaults. Every 2.x
call form still compiles, and a test pins that (`MigrationSourceCompatibilityTests`):

| 2.x call | 3.0 signature |
|---|---|
| `App.run()` | `run(on:clock:mouse:)`, all defaulted |
| `RealBackend()` | `init(detectsTerminalColors: Bool = false)` |
| `KeyDecoder(maxPasteBytes:)` | `init(maxPasteBytes:recognizesColorReplies:)` |
| `KeyReader(terminal:maxPasteBytes:)` | `init(terminal:maxPasteBytes:recognizesColorReplies:)` |
| `DesignContext(appearance:…surface:)` | the same plus `increasedContrast`, `theme`, `terminalColors`, all defaulted |
| `AppleTokenResolver(symbols:context:)` | gained a defaulted `theme` |

One behaviour change inside a call that still compiles: `App.run()` now defaults its backend to
`RealBackend(detectsTerminalColors: true)`, so the app asks the terminal for its colours at start (about 150 ms at most; a terminal
that ignores the question is not waited on). Pass `RealBackend()` to opt out.

## 6. Things that now work and used not to

- `App.run` runs the Elm loop: `Cmd` and `Subscription` are interpreted, resize and Ctrl-C and the signals are handled, and the
  terminal is restored on the way out ([RunningAnAppGuide](RunningAnAppGuide.md)). An app that worked around it by hand-rolling a loop
  can delete the loop.
- Mouse input now reaches `mapEvent` as `Event.mouse`. In 2.x every key was wrapped as `Event.key`, so mouse events never arrived
  as such.
- `ManualClock` lets a test run an app on virtual time.

## 7. Where the shell kit went

The command-line renderer for an app shell's models (sign-in, enrollment and message screens, section tabs, key help) is not in this
package: it lives in a separate package, because a public package cannot depend on a private one. Nothing here needs it.
