# SwiftCLIKit

Pure Swift terminal abstraction library -- raw mode, input parsing, line editing, and rendering primitives with zero C dependencies.

> **SwiftGUIKit** — the cross-surface UI kit built on SwiftCLIKit: describe a UI
> once as a semantic scene graph and render it to a terminal *and* native SwiftUI,
> with Apple's HIG as the baseline. See **[Documentation/SwiftGUIKit.md](Documentation/SwiftGUIKit.md)**.

## Requirements

- **Swift 6.2+** — the manifest is `swift-tools-version: 6.2`; earlier toolchains cannot parse it
- macOS 14+, iOS 17+, visionOS 1+, watchOS 10+ or tvOS 17+, or Linux
- `SwiftGUIKit` (and the products that import it) depends on the public
  [`DesignTokens`](https://github.com/jpurnell/DesignTokens) package (version 1.0.0 or later, Foundation-only,
  builds on Linux). It is fetched over HTTPS and needs no credentials; `SwiftCLIKit` and
  `SwiftCLIKitSSH` do not use it.

## Installation

Add to your `Package.swift`:

```swift
dependencies: [
    .package(url: "https://github.com/jpurnell/swift-cli-kit.git", from: "3.0.0"),
]
```

`jpurnell/swift-cli-kit` is the public repository; each release lands there as one
clean-history commit with its tag. `3.1.2` requires DesignTokens version 1.0.0 or later (it was capped below 1.0) and changes nothing else; `3.1.0` reads ECDSA P-384 SSH host keys beside Ed25519 and makes the ephemeral host key P-384 (an existing Ed25519 key file loads as before); `3.0.3` replaces a flaky SSH test and changes nothing in the library; `3.0.2` requires DesignTokens 0.29.1, so the package builds on toolchains older than Xcode 27 (3.0.1 was not enough). `3.0.0` makes `App.run` run an Elm-style loop, adds `Node.custom`, live themes, terminal colour detection and a widget playground, and renames `Theme`, `ColorRole` and `TypeRole` (see [the migration guide](Documentation/MigratingTo3Guide.md)); `2.8.0` raises the swift-crypto minimum to 5.1.2 and changes nothing else; `2.7.0` names text areas for accessibility (`TextArea(text:label:)`, and `Node.textArea` gains a `label`); `2.6.1` gives watchOS wheel pickers room to show their rows and gives tvOS controls accessibility labels; `2.6.0` adds watchOS 10 and tvOS 17, where `SwiftGUIKitSwiftUI` renders the whole scene with each platform's own controls, and takes the accent from the public `DesignTokens` package; `2.5.1` clears the macOS 26 SDK concurrency warnings in `SwiftUIRenderer`; `2.5.0` makes a local terminal's `nextKey()` cancellable and delivers a lone Escape; `2.4.0` adds `SSHServer.listen` (a server you can address and stop) and `ANSICodes.eraseLine`; `2.3.0` lets SSH sessions read keys (`await backend.nextKey()`); `2.2.1` makes `TestBackend.submitRender(_:)` public; `2.2.0` adds `SSHSession.clientIdentity` and
`AuthMode.verifier`; `2.1.0` is the first release whose floor is macOS 14; `2.0.0` needs macOS 15.

Then depend on the products you need — `SwiftCLIKit` for the terminal layer,
`SwiftGUIKit` for the cross-surface scene graph:

```swift
.target(
    name: "MyTool",
    dependencies: [
        .product(name: "SwiftCLIKit", package: "swift-cli-kit"),
    ]
)
```

## Quick Start

```swift
import SwiftCLIKit

let terminal = RawTerminal()
let reader = KeyReader(terminal: terminal)

while let key = reader.readKey() {
    if case .ctrlC = key { break }
    print("Key: \(key)")
}
```

## Serving over SSH

`SwiftCLIKitSSH` serves an app to each SSH connection. Who can reach the server and who it
lets in are both explicit:

```swift
import SwiftCLIKitSSH

let server = SSHServer(
    port: 2222,                                   // host defaults to 127.0.0.1
    configuration: SSHConfiguration(
        authMode: .password { user, password in   // required — there is no default
            user == "admin" && password == "secret"
        }
    )
)
```

Pass `host: "0.0.0.0"` to accept connections from other machines. `authMode: .none` admits
every client and is for development on loopback. Upgrading from 1.x: see the migration table
in [CHANGELOG.md](CHANGELOG.md).

**SSH here is not post-quantum.** swift-nio-ssh negotiates only classical key exchange
(curve25519 and the NIST curves; checked at 0.15.0, 2026-10-24). A session recorded today,
including any password typed into it, could be decrypted by a future quantum computer, and
OpenSSH 10.1+ clients warn about this on every connection. If that matters for your
deployment, put the app behind OpenSSH or behind TLS, both of which already negotiate hybrid
post-quantum key exchange.

**Host key.** A server other machines can reach should load its key from a file:
`hostKeySource: .filePath("/etc/myapp/ssh_host_ecdsa_key")`, made with
`ssh-keygen -t ecdsa -b 384 -N ""`. The file may hold an ECDSA P-384 key (since 3.1.0, and the
recommended type; it is the strongest host key swift-nio-ssh presents that is read here) or an
Ed25519 key; P-256 and P-521 are refused. Neither type is post-quantum. The package never
replaces a key on its own: pointing an existing server at a new key file changes its host key,
and every client must then replace its known-hosts entry. See "Host key sources" in
[the guide](SwiftCLIKitGuide.md).

A session reads what the client types with `await backend.nextKey()`, which returns `nil` when
the client disconnects.

`session.clientIdentity` says who was admitted and with what: the username and a password, a
public key in OpenSSH form, or nothing. `SSHConfiguration.maxAuthAttempts` (default 6) closes a
connection that keeps guessing, and a `.password` validator runs on a thread pool, so a slow,
strong KDF doesn't stall other connections.

## Documentation

- [SwiftCLIKitGuide.md](SwiftCLIKitGuide.md) — the terminal toolkit.
- [Documentation/SwiftGUIKit.md](Documentation/SwiftGUIKit.md) — the cross-surface UI kit (terminal + SwiftUI), including adding a node of your own.

New in 3.0.0:

- [Documentation/MigratingTo3Guide.md](Documentation/MigratingTo3Guide.md) — moving from 2.x: three renames, four enums that gained a case, the DesignTokens floor, and the call forms that still compile.
- [Documentation/RunningAnAppGuide.md](Documentation/RunningAnAppGuide.md) — `App.run`, the runtime, and testing an app with `ManualClock`.
- [Documentation/SwitchingThemesGuide.md](Documentation/SwitchingThemesGuide.md) — changing the theme of a running app.
- [Documentation/TerminalColorsGuide.md](Documentation/TerminalColorsGuide.md) — asking the terminal for its colours, and `Event.terminalColors`.
- [Documentation/PlaygroundGuide.md](Documentation/PlaygroundGuide.md) — `swift run swiftclikit-playground`: browse every widget, change it live, switch themes and terminal capabilities.

## License

MIT
