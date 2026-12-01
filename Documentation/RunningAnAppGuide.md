# Running an app

`App` is the Elm architecture for a terminal: a model, an `update` that handles messages and returns commands, a `view` that
draws the model, and optional subscriptions and an event mapper. `App.run` is the engine that drives it. You give it a
`TerminalBackend` and, if you want to control time, a clock; it does the rest, and puts the terminal back however it ends.

## A complete app

```swift
struct Model: Sendable {
    var count = 0
    var seconds = 0
}

enum Message: Sendable {
    case increment, decrement, tick, quit
}

let app = App<Model, Message>(
    initialModel: Model(),
    update: { model, message in
        switch message {
        case .increment: model.count += 1; return [.none]
        case .decrement: model.count -= 1; return [.none]
        case .tick:      model.seconds += 1; return [.none]
        case .quit:      return [.quit]
        }
    },
    view: { model in
        { frame in
            frame.writeText("Count: \(model.count)", x: 0, y: 0)
            frame.writeText("Seconds: \(model.seconds)", x: 0, y: 1)
        }
    },
    // A one-second timer, for as long as the model asks for it. The key is what identifies it.
    subscriptions: { _ in [.timer(key: "clock", every: .seconds(1)) { .tick }] },
    mapEvent: { event in
        guard case .key(let key) = event else { return nil }
        switch key {
        case .character("+"): return .increment
        case .character("-"): return .decrement
        case .character("q"): return .quit
        default: return nil
        }
    }
)
```

## Running it, and testing it

```swift
// In a program: the terminal, until the app quits.
try await app.run()

// In a test: a scripted keyboard, a virtual screen and a clock you move by hand.
let backend = TestBackend(width: 20, height: 2)
let clock = ManualClock()
let running = Task { try await app.run(on: backend, clock: clock) }

await backend.inject(.key(.character("+")))
await clock.advance(by: .seconds(3))            // three timer ticks, without waiting
await backend.inject(.key(.character("q")))
try await running.value

backend.currentBuffer[0, 0].character            // "C", the first letter of "Count: 1"
backend.callLog                                  // raw mode on, alternate screen on, cursor hidden, ... and all of it undone
```

The same `run` works on a real terminal, on `TestBackend`, on the SSH backend, and on any backend you write, because the loop is
written against `TerminalBackend` and nothing else. `TestBackend.renderHistory` holds every frame; `callLog` holds the terminal
lifecycle calls in order.

## What `run` does

1. **Sets the terminal up**: raw mode, the alternate screen, a hidden cursor (and mouse tracking, if you pass `mouse: true`). If raw
   mode cannot be entered, `run` throws that error and does nothing else.
2. **Draws the initial model**, then handles **one message at a time**, in the order they arrive. A key, mouse or resize event goes
   through `mapEvent`; a message from a command or a subscription arrives as it is.
3. For each message: runs `update`, interprets the commands it returned, makes the subscriptions match the new model, and draws.
   Only the cells that changed are written. An event `mapEvent` does not map is not a message and does not redraw (a resize
   redraws everything).
4. **Leaves** when `update` returns `.quit`, when the task that called `run` is cancelled (it returns normally, it does not throw),
   when input ends, or when the OS sends SIGINT, SIGTERM or SIGHUP. Ctrl-C quits too, unless `mapEvent` returns a message for it.
   **Every way out puts the terminal back, once**: cursor, alternate screen, mouse, raw mode, in reverse.

## Commands and subscriptions

| You return | What happens |
|---|---|
| `.none` | nothing |
| `.quit` | the loop ends after this message's draw (inside a `.batch` too) |
| `.task Ellipsis` | runs concurrently; the message it returns is posted back |
| `.task(perform:onError:)` | the same; if it throws, `onError`'s message is posted instead |
| `.batch([...])` | every member runs; the batch quits if any member does |
| `.delay(d, then: m)` | posts `m` after `d` on the injected clock, counted from when you returned it |

A **subscription** is identified by its key. Each time the model changes, the runtime compares the keys you now ask for with the
ones running: a new key starts, a key you stopped returning is cancelled, and a key still there is left alone, so **changing a
timer's interval needs a new key**. A timer is fixed-rate (ticks do not drift with how long handling takes) and does not post a
tick while the last one is still waiting for the loop, so a slow `update` cannot build a backlog. A `.stream` subscription posts
what its producer returns until the producer returns `nil`.

## Time

The runtime reads time only from the clock you pass (`ContinuousClock` by default). That is what makes `ManualClock` work: nothing
in the loop sleeps in real time, so a test that advances an hour takes microseconds. Wait for an effect before the next
`advance(by:)`, because the loop runs on its own tasks: advance one interval, wait for the message to be handled, advance again.

## Ctrl-Z

An app run with `App.run` steps aside for Ctrl-Z like any other program. The terminal is put back first (cursor shown, alternate screen
left, mouse tracking off, line mode and echo on), then the process stops; `fg` continues it, the terminal is set up again, and the whole
screen is drawn from scratch (it may have been used, or resized, in the meantime). Your `model` is untouched.

In raw mode Ctrl-Z is the byte 0x1A, so the runtime does this when `mapEvent` returns `nil` for `.key(.character("\u{1A}"))`, as it quits for
Ctrl-C. **An app that maps every key to a message never gets this**: return `nil` for it (the playground does), or handle it yourself by
mapping it to a message. A `kill -TSTP` from outside (or a terminal that still turns Ctrl-Z into SIGTSTP) does the same, and a `kill
-CONT` after a `kill -STOP` redraws the screen.

**Where it cannot suspend, Ctrl-Z is ignored.** Suspending needs a shell with job control to resume the process, and some ways of running a program
have none: `ssh -t host 'command'` runs the command as the session leader of its own terminal, with nothing in that session to bring it back,
and a program with no controlling terminal, or one that is not the terminal's foreground job, is the same. There the kernel would discard the stop
anyway, so the runtime asks first (`SignalSource.canSuspend()`) and does nothing: the screen is not torn down and redrawn. To suspend over SSH, log in
to an interactive shell (`ssh host`) and run the program there. The stop is sent to the whole foreground process group, as the terminal driver would
for Ctrl-Z, so a wrapper such as `swift run` stops with it.

If raw mode cannot be entered again after the stop, `run` throws that error and the terminal is left as the shell expects it.
`TestBackend` shows the order in `callLog`: `showCursor`, `leaveAlternateScreen`, `disableRawMode`, then `enableRawMode`,
`enterAlternateScreen`, `hideCursor`.

To check it by hand: run `swift run swiftclikit-playground`, press Ctrl-Z, see the shell prompt, type `fg`. (Checked in Terminal.app: zsh says
"suspended" and `fg` redraws the whole screen.)

A terminal can claim Ctrl-Z for itself, and then the app never sees the key: Ghostty with `keybind = ctrl+z=close_surface` asks to close the window
instead. That is the terminal's configuration, not the app's; `kill -TSTP <pid>` from another tab takes the same path without the key.

## Limits

- A backend's `nextKey()` must return when its task is cancelled, or `run` cannot return after cancellation. `RealBackend` and
  `TestBackend` do.
- `RealBackend` enters raw mode when it is created and restores it when it is released, or when it is told to (`disableRawMode()`, which a
  suspend does).
- A resize is polled every 100 ms unless the backend streams resizes (`RealBackend` does, from SIGWINCH).
