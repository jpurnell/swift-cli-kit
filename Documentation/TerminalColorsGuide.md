# Terminal colours

A terminal's own background and foreground are not yours to choose, and a colour that reads well on a dark terminal can disappear on a
light one. SwiftCLIKit asks the terminal what its default colours are, tells your app as an event, and lets the resolver fit the
accent to the background the person actually has.

## In an app

```swift
import SwiftCLIKit
import SwiftGUIKit

struct Model: Sendable {
    var context = DesignContext.terminalTruecolor
}

enum Message: Sendable {
    case terminalColors(TerminalColors)
    case quit
}

let app = App<Model, Message>(
    initialModel: Model(),
    update: { model, message in
        switch message {
        case .terminalColors(let colors):
            // Keep what the terminal told us in the context; the resolver fits the accent to its real background.
            model.context.terminalColors = colors
            return []
        case .quit:
            return [.quit]
        }
    },
    view: { model in
        { frame in
            CellRenderer(resolver: TerminalTokenResolver(), context: model.context)
                .render(.paragraph(text: "Hello", alignment: .left, wrap: false, color: .accent), into: &frame)
        }
    },
    mapEvent: { event in
        switch event {
        case .terminalColors(let colors): return .terminalColors(colors)   // at start, and whenever the terminal reports a change
        case .key(.character("q")): return .quit
        default: return nil
        }
    }
)
```

`App.run` asks the terminal once, **after the terminal is set up and before it reads any key**, and sends the answer as
`Event.terminalColors` *before the first frame is drawn*, so even the first frame is already fitted. If the terminal reports a change
later (a late answer, or a new one), it arrives as the same event.

## What is fitted

When `DesignContext.terminalColors` has a background, the terminal resolver moves the **accent** (in lightness, keeping its hue) to the
nearest colour that reaches a contrast of 3:1 against that background. If no colour of that hue can (mid-grey is the usual case), the
accent becomes the terminal's own foreground in bold, as it does on a terminal with no colour. Nothing else is fitted: status colours
keep their hue, and `statusGlyph` always gives the glyph (a check, a warning sign, a bang), so colour is never the only carrier of
meaning. With no terminal colours in the context, everything resolves exactly as it did.

## Where the answer comes from

In this order (`TerminalColors.resolve`): `SWIFTCLIKIT_BACKGROUND` (`dark`, `light` or `#RRGGBB`), then what the terminal reported,
then `COLORFGBG`, then an assumption of dark. `TerminalColors.confidence` says which. **If `SWIFTCLIKIT_BACKGROUND` holds a usable
value the terminal is not asked at all.** `SWIFTCLIKIT_FOREGROUND` (`#RRGGBB`) overrides the foreground.

The question is two OSC queries (10 for the foreground, 11 for the background) followed by primary device attributes. Every terminal
answers the last one, after the others, so its reply means "that is everything I will tell you": a terminal that ignores the colour
questions is not waited on for the whole timeout (150 ms at most). `TerminalColors.detect` never throws and never waits longer: any
failure gives the answer the environment alone gives.

```swift
let colors = await TerminalColors.detect()                  // the process's own terminal
let colors = await TerminalColors.detect(channel: nil)      // the environment alone
```

## The cost, and how to switch it off

A terminal's reply arrives on the keyboard's input. To keep it from being read as keystrokes, the reader recognises `ESC ] 10;` and
`ESC ] 11;` replies and sets them aside. Some terminals send Alt-] as `ESC ]`, so this is **off unless asked for**:
`App.run`'s default backend asks for it (`RealBackend(detectsTerminalColors: true)`); a `RealBackend` you create yourself does not,
so pass it `true` to opt in. While it is on, `ESC ]` not followed by `10;` or `11;` is reported as a bare Escape and the `]` and the
byte after it are dropped. If that matters to your app, create the backend yourself with detection off.

## Seeing what your terminal does

`swift run swiftclikit-probe-terminal` asks the terminal it runs in and prints the exact bytes that came back, how long they took and
the library's verdict, so "does this terminal answer?" is a measurement. Terminal.app, Ghostty, iTerm2, tmux and SSH (from Terminal.app) have each been measured to answer, in about a millisecond or
three (see the changelog for 3.0.0 and later); for any other terminal, run it and look.

## Testing

`TestBackend` takes the colours to detect (`backend.terminalColors = ...`) and can report a change (`changeTerminalColors(_:)`). Real
terminal behaviour is tested against a scripted pseudo-terminal: one that answers, ignores OSC, answers late, sends garbage or goes
away, with the terminal's settings checked afterwards.
