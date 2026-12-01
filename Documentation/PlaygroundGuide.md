# The playground

`swift run swiftclikit-playground` opens a terminal app that shows every `Node` the library can draw, lets you change its parameters live, and
lets you switch the theme and the terminal's capabilities to see what an app would get.

| Key | Does |
|---|---|
| ↑ ↓ | Move through the demos; the demo beside the list follows |
| Enter | Change the demo's parameters (Esc returns to the list) |
| Tab | Next parameter |
| + / - | Raise or lower the parameter (a toggle flips; a choice wraps) |
| t / T | Next / previous theme (any of DesignTokens' themes, in `ThemeCatalog` order) |
| c | Colour depth: truecolor, 256, 16, none |
| g | Glyphs: unicode or ASCII |
| i | Increased contrast |
| a | Appearance: dark, light, high contrast |
| l | A guided lesson; `n` moves to the next step once the step's check passes |
| q | Quit |

Every setting in the status line is a field of `DesignContext`, so what you see is what an app gets by setting the same field. On start
the playground asks the terminal for its colours (`Event.terminalColors`) and fits the accent to them, so on a light terminal the accent
is already readable.

## How it is built

- One demo per `Node` case, in `Sources/SwiftCLIKitPlayground/Demos.swift`. A test reads `Node.swift` and fails when a case has no demo,
  so the playground cannot silently fall behind the library.
- `PlaygroundModel` is a plain value: a key goes in, a new model comes out. The tests drive it with keys and never touch a terminal.
- Lessons are data (`Lessons.swift`): prose, the demo to show, and a check on a parameter.

## Not here yet

The DocC tutorial pages and compiled snippets; a hosted "try it" over SSH. See `project/plans/proposals/2026-11-29_Playground_Slice1.md`.
