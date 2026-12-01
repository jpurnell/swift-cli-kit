# Building a counter

Build a small program with a model, messages, a view and a timer, then run it, and test it without a terminal.

## Overview

An ``App`` is four things: the state (a *model*), the things that can happen to it (*messages*), how a message changes it
(*update*), and how it looks (*view*). The program below counts key presses and seconds. The code in this article is compiled
with the package, so it builds.

### The model and the messages

@Snippet(path: "SwiftCLIKit/Snippets/CounterApp", slice: "model")

The model is a plain value. Messages are an enum: everything that can happen to the app is one of these cases, whether a key press,
a timer tick or the result of a command.

### Update

@Snippet(path: "SwiftCLIKit/Snippets/CounterApp", slice: "update")

`update` changes the model and returns commands, work to be done afterwards (a network call, a delay). A ``Cmd`` that quits ends the
program. Because messages are handled one at a time, `update` never needs a lock.

### View

@Snippet(path: "SwiftCLIKit/Snippets/CounterApp", slice: "view")

`view` returns a function that draws into a ``Frame``. The runtime calls it after every message and writes only the cells that
changed.

### Keys

@Snippet(path: "SwiftCLIKit/Snippets/CounterApp", slice: "events")

`mapEvent` turns a raw ``Event`` into one of your messages, or `nil` to ignore it. Ctrl-C quits and Ctrl-Z suspends the program
unless you map them yourself.

### Run it

@Snippet(path: "SwiftCLIKit/Snippets/CounterApp", slice: "run")

A ``Subscription`` is something the app wants for as long as its model asks: here a timer. Its key identifies it, so changing the
interval means giving it a new key.

## Test it without a terminal

The same app runs on a scripted terminal with a clock you move by hand, so a test that waits ten seconds takes microseconds.

```swift
import SwiftCLIKit

/// Runs any app on a scripted terminal and virtual time: one key press, one second, then quit.
func runForASecond<Model: Sendable, Message: Sendable>(_ app: App<Model, Message>) async throws {
    let backend = TestBackend(width: 20, height: 2)
    let clock = ManualClock()
    let running = Task { try await app.run(on: backend, clock: clock) }

    await backend.inject(.key(.character("+")))
    await clock.advance(by: .seconds(1))
    await backend.inject(.key(.character("q")))
    try await running.value
}
```
