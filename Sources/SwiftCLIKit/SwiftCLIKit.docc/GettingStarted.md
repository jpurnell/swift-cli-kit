# Getting started

Add SwiftCLIKit to a package and put a first line on the terminal.

## Add the package

```text
// Package.swift
.package(url: "https://github.com/jpurnell/swift-cli-kit.git", from: "3.0.0"),
// ...
.product(name: "SwiftCLIKit", package: "swift-cli-kit"),
```

SwiftCLIKit needs Swift 6.2 or later and runs on macOS 14, iOS 17, tvOS 17, watchOS 10, visionOS 1 and Linux.

## Read keys

``RawTerminal`` turns off line buffering and echo, so each key arrives as it is pressed, and puts the terminal back when it is
released. ``KeyReader`` turns the bytes into ``Key`` values.

```swift
import SwiftCLIKit

let terminal = RawTerminal()
let reader = KeyReader(terminal: terminal)

while let key = reader.readKey() {
    if case .ctrlC = key { break }
}
```

## Or let the runtime do it

Reading keys and redrawing by hand is the foundation. For a program with state, describe it instead and let ``App`` run it: see
<doc:BuildingACounter>.

## Where to go next

The repository's guides cover each part in depth: running an app and testing it on virtual time, switching themes while an app
runs, asking the terminal for its colours, and moving from SwiftCLIKit 2.x.
