# Changelog

All notable changes to SwiftCLIKit will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

## [3.1.2] - 2026-12-13

Dependency floor only. No source change and no API change.

### Changed

- **DesignTokens is now required from 1.0.0** (was 0.29.2). `from: "0.29.2"` caps below 1.0, so a package that also
  depends on DesignTokens 1.x could not resolve alongside this one; `swift-cli-kit-auth` needs this release for that
  reason. A full `swift package update` resolves DesignTokens 1.1.0, and the lockfile pins it. Other floating pins moved
  in the same update (swift-crypto 5.2.0, swift-nio 2.106.0, swift-nio-ssh 0.15.4, swift-system 1.9.1, swift-asn1).
  On macOS with Swift 6.4.3 the build is clean and all 1,343 tests pass; no fixture needed regenerating.

## [3.1.1] - 2026-12-08

The package builds on Linux again. No source change and no API change.

### Fixed

- **Linux build.** DesignTokens 0.25.0 to 0.29.1 did not compile on Linux (a call that only full Foundation has, behind
  an import that prefers `FoundationEssentials`), so this package did not either: the failure was in the dependency
  and none of this package's own sources were reached. The minimum is now DesignTokens 0.29.2, which fixes it, and
  the lockfile pins it. On Ubuntu x86_64 with Swift 6.4.3 the package builds and 1,276 of 1,283 tests pass.

### Known

- **Seven tests in `OSSignalsSuspendTests` fail on Linux** when run over SSH with no terminal attached: SIGTSTP,
  SIGCONT and SIGQUIT are never observed. Not investigated; it may be the missing terminal and not the code.

## [3.1.0] - 2026-12-08

The SSH server reads ECDSA P-384 host keys, and the keys it generates are P-384. Additive: an Ed25519 key file loads exactly as before, no signature changed, and no existing server's host key changes unless its operator points it at a new file.

### Added

- **ECDSA P-384 host keys.** `SSHServer.HostKeySource.filePath` reads an unencrypted `ecdsa-sha2-nistp384` key in OpenSSH's format (`ssh-keygen -t ecdsa -b 384 -N ""`) as well as `ssh-ed25519`. P-384 is the strongest host key swift-nio-ssh 0.15.2 can present that the loader reads, and the recommended type for a new server; neither type is post-quantum. The file is checked as strictly as an Ed25519 one: the curve name is `nistp384` in both sections, the public point is the 97-byte uncompressed form (a compressed point is refused) and is the same in both sections, the private scalar is a well-formed positive SSH mpint (49, 48 or fewer bytes, all read; a negative value, an unnecessary leading zero, zero and anything over 48 bytes refused), the key swift-crypto derives from the scalar is byte for byte the stated point, and the padding is 1, 2, 3, …. The key is built with swift-crypto's `P384.Signing.PrivateKey`; the package does no curve arithmetic of its own.
- **`SSHServer.HostKeySource.supportedKeyTypes`** (`["ecdsa-sha2-nistp384", "ssh-ed25519"]`), and **`SSHServer.HostKeyError` is `CustomStringConvertible`**: each case describes itself in a sentence, and `unsupportedKeyType` names the types that are read. No case was added or changed.
- **`cryptography-inventory.json`.** Records the classical-algorithm uses in the package with an owner and a review date (2027-06-08), both in `SSHHostKey.swift`: the P-384 host key (recommended, and what the ephemeral key is) and the Ed25519 host key (existing key files only; an interim exception). swift-nio-ssh 0.15.2 offers Ed25519 and ECDSA P-256, P-384 and P-521 host keys and no post-quantum signature type. The `crypto-algorithm` checker reads the file and counts both `Curve25519.Signing` sites as covered.

### Changed

- **`.generateEphemeral` generates an ECDSA P-384 key** (it was Ed25519). An ephemeral key is new on every start, so this replaces no key a client could have recorded. A client configured to accept only `ssh-ed25519` host keys (`HostKeyAlgorithms`) will not connect to a server using the ephemeral key; give such a server a key file.

### Not changed, and why

- **P-256 and P-521 keys are still refused** (`unsupportedKeyType`). P-256 is a 256-bit curve like Ed25519, and the interim choice above 256 bits is P-384, so the loader reads one ECDSA curve.
- **The package never changes a server's key.** It does not write, convert or migrate key files. Moving an existing server from Ed25519 to P-384 changes its host key: every client that has connected before refuses the connection until its known-hosts entry is replaced. That is the operator's change to plan; see "Host key sources" in `SwiftCLIKitGuide.md`.
- **Still not post-quantum.** OpenSSH's `ssh-mldsa44-ed25519` host key type exists, but swift-nio-ssh cannot present it, and its key exchange is classical.

### Tests

- 28 tests (38 cases) in `SSHHostKeyP384Tests`, against keys `ssh-keygen` (OpenSSH 10.5p1) wrote: three P-384 keys chosen from 1,500 generated for the three mpint lengths of the scalar (49, 48 and 47 bytes), each compared with `ssh-keygen -y`'s output; an encrypted P-384 key; a P-521 key; and the existing P-256 one. The refusals start from those files with one field altered. One test completes key exchange against the in-process server with the P-384 key, which swift-nio-ssh's client reports only after verifying the server's signature with it.

## [3.0.3] - 2026-12-07

### Fixed

- **A flaky SSH test.** `SSHListenTests.closes()` checked that a closed listener stops accepting by connecting to its freed port and expecting a refusal. Every SSH test binds port 0, so the system could hand that port to another test's server running in parallel, which accepted the probe: the public repository's CI failed this way once on 3.0.2 (it passed 15 runs locally and 40 on a second machine). The check is now `SSHListenerCloseTests`, which asks the listener's own channel whether it is still active, and `closes()` keeps the public half (close ends `waitUntilClosed()`, closing twice is no error). `SSHListener.channel` is internal instead of private so the test can see it. No behaviour change in the library.

## [3.0.2] - 2026-12-07

### Fixed

- **3.0.1 did not fix the build on Xcode 26.6; this does.** 3.0.1 cleared the platform-floor error in DesignTokens, which exposed a second one behind it: `ThemeWater.swift` (DesignTokens 0.19.0 to 0.29.0, pulled in because 3.0.1 moved the requirement from 0.18.0 to 0.25.1) made Xcode 26's type checker give up ("unable to type-check this expression in reasonable time"). `SwiftGUIKit` now requires DesignTokens **0.29.1**, whose CI builds its libraries on Xcode 26.6. Test: `PlatformFloorTests.designTokensBuildsOnOlderToolchains`.

## [3.0.1] - 2026-12-05

### Fixed

- **3.0.0 did not build on toolchains older than Xcode 27.** DesignTokens 0.16.0 to 0.25.0 declared no platform floors, so Xcode 26.6 built it at macOS 10.13, where `withoutEscapingSlashes` does not exist. `SwiftGUIKit` now requires DesignTokens **0.25.1**, which declares them. This was the `build`, `test`, `unreachable` and `xcode-build` failure in the public repository's CI. Test: `PlatformFloorTests`.

### Changed

- Example addresses in the SSH documentation and tests now use the reserved `192.0.2.0/24` range instead of private `10.0.x.x` addresses. No behaviour change in the library.

- **Measured in iTerm2** (owner, 2026-12-02, `TERM_PROGRAM=iTerm.app`, a light profile): both colours and the device attributes back in 3.7 ms, 79 bytes. iTerm2 ends its replies with ST (`ESC \`), where Terminal.app, Ghostty and tmux use BEL, and the library read them correctly: background #FAFAFA, foreground #101010, `dark=false`, confidence `queried`, so the Swiss accent (2.21:1) was fitted to #DE7401 at 3:1 and #B35C00 at 4.5:1. Ctrl-Z in the playground printed `zsh: suspended` and `fg` printed `continued`. That completes the terminals planned for measurement; there is nothing left unmeasured in the 3.0.0 plan.

## [3.0.0] - 2026-12-01

SwiftCLIKit 3.0.0 makes `App.run` real and adds what the framework was missing around it. **Breaking:** `Theme`, `ColorRole` and `TypeRole` are renamed (`TerminalTheme`, `GUIColorRole`, `GUITypeRole`); `Event`, `Node` and `NodeAction` each gain a case (`terminalColors`, `custom`, `custom`); `TerminalTokenResolver(theme:)` takes a DesignTokens theme; DesignTokens is required from 0.16.0. Everything else is additive, and the 2.x call forms the API diff reports as removed still compile. See `Documentation/MigratingTo3Guide.md`; the ledger is `project/plans/proposals/2026-11-26_3.0.0_Scope.md` section 5. The entries below were written as the work landed, newest first; the 3.0.0-beta.1 section after them is what the first beta carried.

- **Several apps in one process now share the signal handlers properly** (found while testing Ctrl-Z). `OSSignals` used to install handlers on creation and put the previous ones back on close, with one set of flags: a second `App.run` in the same process (a test suite runs many) could reset the first's flags, take its handlers away when it closed, or, for a SIGTSTP raised in a test, leave the process stopped by the default action. The handlers are now installed by the first source and put back by the last (reference-counted); each source keeps its own view of how many of each signal it has seen, so every source hears every signal sent after it was made and none can take another's. 4 new tests.

- **The surface-recipe layer** (3.0.0; ADR-003 amended). `TokenResolver` gains two **defaulted** requirements, `surface(_:state:in:)` returning `ResolvedSurface?` and `windowControls(in:)` returning `ResolvedWindowControls?`, so existing resolvers compile and answer `nil`. `TerminalTokenResolver` reduces a DesignTokens recipe to what a cell can show: square or rounded corner, the first side with stripes (heavy at two points or more), the first solid fill and the ink; no fill and the terminal's own colours on the mono floor; a state without a recipe takes `rest`. The playground's new "Surface recipes" demo is its consumer. `AppleTokenResolver` does not implement it (it answers `nil`), and nothing in SwiftGUIKit draws chrome from recipes yet. 10 tests, expected values read from the themes' own recipes.

- **A DocC catalogue for SwiftCLIKit** (`Sources/SwiftCLIKit/SwiftCLIKit.docc`): a landing page with the main types, "Getting started" and "Building a counter". The counter article's code is a compiled SwiftPM snippet (`Snippets/CounterApp.swift`, sliced into model, update, view, events and run), so the article cannot drift from code that builds, and its testing block is run by `BuildingACounterExampleTests`. `swift package generate-documentation --target SwiftCLIKit` builds it with no warnings. Not done: DocC `@Tutorial` pages (a tutorial's code files are not compiled, which is what the snippet-based article avoids).

- **Fixed: terminal colour detection did not work in any real terminal on macOS** (found by running `swiftclikit-probe-terminal` inside tmux, 2026-11-30). `TTYQueryChannel` opens `/dev/tty`, and macOS does not support `poll(2)` on it: it reports the descriptor invalid, which the channel read as "the terminal went away", so every query ended at once with nothing and the library fell back to the environment. The pseudo-terminal tests open the device directly, where `poll` works, so they passed. The channel now reads the descriptor directly when `poll` reports it invalid, and still treats a hang-up as the terminal going away. Measured in tmux 3.8: both colours and the device attributes back in 3.4 ms. Terminal.app, iTerm2, Ghostty and SSH are still unmeasured.

- **Ctrl-Z works** (3.0.0; ADR-002 amended; `Documentation/RunningAnAppGuide.md`, "Ctrl-Z"). The runtime puts the terminal back, stops the process, and on continue sets the terminal up again and redraws everything. Ctrl-Z in raw mode is the byte 0x1A, so it counts when `mapEvent` returns `nil` for `.key(.character("\u{1A}"))` (an app that maps every key never suspends: return `nil` for it); SIGTSTP and SIGCONT from outside are handled too. `RealBackend.enableRawMode()`/`disableRawMode()` now really re-enter and leave raw mode (they were no-ops, so a stopped app left the shell in raw mode). New internal pieces: `TerminalSession.suspend()`/`resume()`, `RawTerminal.leaveRawMode()`/`enterRawMode()`, `SignalRequest.suspend`/`.resume`, `SignalSource.stopProcess()`. Tested with a real process on a pseudo-terminal (it stops, the terminal is restored, it continues and redraws), 10 runs in a row. **Not tested:** the SIGTSTP stop (a real shell with job control); the pty test's process has no controlling terminal and so stops with SIGSTOP. **Repaired:** ADR-001 to ADR-003 were deleted from `project/decisions/architecture_decisions.md` by commit `0e85a5a` (my ADR-004 write truncated the file first); restored from `0e85a5a~1`.

- **Dependents checked against 3.0.0-beta.1** (`plans/proposals/2026-11-26_3.0.0_Scope.md` §5c). One more source break than the ledger had: a `switch` over `Event` in a command-line game client needs `.terminalColors`; the migration guide already says so. Four dependents now require `from: "3.0.0-beta.1"`.

- **Migration guide for 3.0** (`Documentation/MigratingTo3Guide.md`): the renames, the new enum cases to handle, the DesignTokens floor, and the 2.x call forms the API diff reports as removed but that still compile. Three tests (`MigrationSourceCompatibilityTests` in SwiftCLIKit, SwiftGUIKit and SwiftGUIKitSwiftUI) pin those call forms exactly as 2.x wrote them.

### Measured and finished after the first cut of this section

- **Ctrl-Z is ignored where nothing could resume the process, and no longer tears the screen down for nothing** (found by the owner running the playground with `ssh -t host 'cd … && …playground'`, 2026-12-01). Over `ssh -t host command` the command is the session leader of its terminal and there is no shell with job control, so the kernel discards the SIGTSTP stop: the app put the terminal back, did not stop, and redrew. The runtime now asks `SignalSource.canSuspend()` first and does nothing where the answer is no. The stop goes to the whole foreground process group, as the terminal driver would (so `swift run` or a wrapper stops with it). **Removed:** the SIGSTOP fallback for a process with no controlling terminal; where the stop is discarded nothing can resume a SIGSTOPped process and the session would hang. Tests: a real zsh with job control on a pseudo-terminal (it prints `suspended`, `fg` redraws, `q` returns to the prompt), and a process with no controlling terminal (Ctrl-Z ignored, still answering), 8 runs each in a row. The guide says where it works.
- **Measured over SSH** (owner, 2026-12-01, Terminal.app into a remote machine): both colours and the device attributes back in 12 ms (`over SSH: yes`; foreground #00FF00, background #000000); the remote terminal is the local one, so the answer is Terminal.app's, relayed.

- **A DocC tutorial, "Build a counter"** (`SwiftCLIKit.docc/Tutorials`): two sections and five steps, each step a whole program (`Resources/counter-step-1…5.swift`) so any of them can be run, with `previousFile:` so DocC shows each step as a diff against the last. Its code is compiled by the gate: `doc-code` now reads `.tutorial` files (quality-gate-swift, branch `feature/doc-code-tutorials`), which is what makes a tutorial safe to ship; it is not run by the gate release the commit hook uses until that checker is released. `swift package generate-documentation --target SwiftCLIKit` builds it with no warnings.

- **Ctrl-Z measured in a real shell** (owner, 2026-12-01): in Terminal.app `swift run swiftclikit-playground`, Ctrl-Z gives `zsh: suspended`, and `fg` redraws the whole playground; this is the SIGTSTP path the pseudo-terminal test cannot reach. In Ghostty it did nothing here because the owner's config binds `ctrl+z` to `close_surface` (the terminal swallows the key; the guide now says so). Not measured: Ctrl-Z over SSH from a terminal that passes the key through.

- **Measured in Terminal.app and Ghostty** (owner, 2026-12-01): both answer the colour questions and the device attributes in about 0.6 ms (`project/plans/proposals/2026-11-26_TerminalColorDetection_Phases2to5.md` has the bytes). iTerm2 and SSH are not measured yet.

## [3.0.0-beta.1] - 2026-11-29

First beta of 3.0.0, tagged `v3.0.0-beta.1` on the private repository only; it has not been exported to the public `swift-cli-kit`. The entry was written after the tag, so the tagged commit's CHANGELOG still lists these under Unreleased. The breaking-change ledger is `project/plans/proposals/2026-11-26_3.0.0_Scope.md` section 5, reconciled against `diagnose-api-breaking-changes v2.8.0`.

### Added

- **`swiftclikit-playground`** (3.0.0; proposal 9, first slice; `Documentation/PlaygroundGuide.md`). A terminal app that shows one demo per `Node` case (21 of them, five groups), with live parameters (a number with a range, a toggle, a choice), theme switching through `ThemeCatalog`, and colour depth, glyph, contrast and appearance switches that set the `DesignContext` an app would get. It asks the terminal for its colours at start. Lessons are data: three steps on the gauge, the progress bar and the list, each with a check. A test reads `Node.swift` and fails when a case has no demo. New unpublished target `SwiftCLIKitPlayground` (tested with `@testable`) and an executable; no public API added. **Not done:** DocC tutorials and compiled snippets, rewriting the examples' tiers on the runtime, a hosted SSH instance.
- **Terminal colour detection** (3.0.0, **breaking: `Event.terminalColors`**; proposal `2026-11-26_TerminalColorDetection_Phases2to5.md`, ADR-004; guide `Documentation/TerminalColorsGuide.md`). `TerminalColors.detect` asks the terminal for its default colours (OSC 10, OSC 11, then device attributes, whose reply ends the wait, so a terminal that ignores OSC is not waited on; 150 ms at most) and resolves the answer with `SWIFTCLIKIT_BACKGROUND`, `COLORFGBG` and an assumption of dark. It never throws; a usable `SWIFTCLIKIT_BACKGROUND` means no question is asked. `TerminalQueryChannel` is the seam and `TTYQueryChannel` a real terminal (echo and line-buffering off for the exchange, settings restored in `close()` and `deinit`). `App.run` detects once, after the terminal is set up and before any key is read, and delivers **`Event.terminalColors` before the first frame**, then on later changes: an exhaustive `switch` over `Event` needs a case or a `default` (none found in any dependent). `DesignContext.terminalColors` carries it, and `TerminalTokenResolver` fits the accent (only) to 3:1 against the real background, keeping its hue, or falls back to the terminal's foreground in bold when none reaches it; status glyphs are always given. `KeyDecoder`/`KeyReader` gain an **opt-in** `recognizesColorReplies` so a reply is never read as keys (some terminals send Alt-] as `ESC ]`, so it is off unless asked; `App.run`'s default backend asks, `RealBackend(detectsTerminalColors:)` is how you do). `ContrastFit.contrastRatio` is public. `TestBackend.terminalColors` and `changeTerminalColors(_:)` drive it in tests. `swift run swiftclikit-probe-terminal` prints what your terminal answers (the measurement is still to be done by a person). **Also fixed:** the runtime wrapped every key as `Event.key`, so mouse input never reached `mapEvent` as `Event.mouse`; it does now.
- **Switch themes on the fly** (3.0.0; proposal `2026-11-26_DesignTokensAdoption_LiveThemes.md`, ADR-003; guide `Documentation/SwitchingThemesGuide.md`). `DesignContext` gains `theme: Theme?` (default `nil`, meaning the resolver's own; a defaulted init parameter, so source-compatible) and `with(theme:)`. `TerminalTokenResolver` reads `ctx.theme ?? self.theme` in `color`, `rule`, `titleRule` and `font`, and `swiss(in:)` gives the tier for a context. `ThemeCatalog` (every DesignTokens theme by default) finds a theme by id, and cycles with `next(after:)` and `previous(before:)`, wrapping, with typed `ThemeSelectionError`s. SwiftUI: `ObservableDesignContext` (`@MainActor @Observable`) holds the context and vends a `resolver` for the theme in force. Switching is assigning the theme in the app's model: the `App` runtime needs to know nothing. A full 200 x 60 repaint into another theme takes about 3 ms. `DesignContext` holds the theme behind a reference (a `Theme` is about 3.5 KB inline and a context is passed by value down recursive renderers; stored inline it overflowed thread stacks in the dashboard's tests), and a test keeps the context to 64 bytes or fewer. **Not built: the surface-recipe layer** (window controls, menu and scroll-bar geometry, `SurfaceRecipe`): nothing here draws chrome from recipes and the terminal mapping is unproven; it can be added without breaking anything. SwiftCLIKit builds and passes its tests against DesignTokens 0.16.0 (the floor) and 0.18.0 (now the pin).

- **`App.run(on:clock:mouse:)` now runs** (3.0.0; proposal `2026-11-26_AppRuntime.md`, ADR-002; guide `Documentation/RunningAnAppGuide.md`). It was a stub that returned immediately, so `App`, `Cmd` and `Subscription` had types and no engine. It sets the terminal up (raw mode, alternate screen, hidden cursor, mouse if asked), draws the model, and handles one message at a time: `mapEvent` → `update` → commands interpreted → subscriptions re-keyed → only the changed cells drawn. **Every way out restores the terminal once**: quit, cancellation (returns normally), end of input, SIGINT/SIGTERM/SIGHUP, a failed task whose error message quits. Ctrl-C quits unless `mapEvent` maps it. It is written against `TerminalBackend` only, so `TestBackend`, the SSH backend and later backends run unchanged. Time comes only from the injected clock (`ContinuousClock` by default): a delay counts from when it was issued, a timer is fixed-rate and skips a tick while the last is still waiting, and a resize is polled every 100 ms unless the backend streams it. `ManualClock` is public. **Not handled: suspend and resume (SIGTSTP/SIGCONT)**: raw mode disables Ctrl-Z and an external `kill -TSTP` leaves the terminal in raw mode. A single consumer loop replaces the proposal's actor (ADR-002). Found while testing: `OSSignals` kept previous signal handlers in a dictionary of optional function pointers, which silently lost `SIG_IGN`; they are stored as addresses now. 59 tests, repeated 20 times without a failure; 10,000 messages in about 0.5 s on `TestBackend`.

- **Backends gain what the `App` runtime needs** (3.0.0, source-compatible: both are defaulted requirements, so existing conformers compile unchanged). `TerminalBackend.resizes: AsyncStream<TerminalSize>?` (default `nil`: the runtime polls `terminalSize()`) and `TerminalBackend.present(_:)`, called with each frame the runtime writes (default: nothing). `RealBackend.resizes` delivers SIGWINCH; `TestBackend.present` records the frame as `submitRender` does, and `TestBackend.callLog` lists the terminal lifecycle calls in order. The runtime's own terminal setup and teardown (`TerminalSession`) is internal: raw mode, alternate screen and cursor are set up in order and put back in reverse, once, on every exit path.

- **`ManualClock`: virtual time for tests** (3.0.0; part of the `App` runtime, `2026-11-26_AppRuntime.md`). A `Clock` that moves only when `advance(by:)` is called, so code that sleeps (a `Cmd.delay`, a timer `Subscription`, the runtime's own polling) can be tested without waiting. `advance` wakes one sleeper at a time, earliest first, and waits for things to settle between wakes, so a loop that sleeps again after each wake fires once per interval even when time moves several intervals at once. `sleeperCount` shows how many tasks are asleep. A cancelled sleeper ends with `CancellationError` and leaves nothing behind.

- **`Node.custom`: the extension point on the closed `Node` enum** (3.0.0, breaking; design `2026-11-28_NodeCustom.md`). A package
  conforms to `RenderableNode` (a `kind`, an optional `id`, an `isSame(as:)` that defaults to value equality for an `Equatable`
  type, and a required `fallback()` made of standard nodes) and wraps it as `.custom(MyNode(...))`. Every surface draws it through its
  fallback; a terminal node can do better by adopting `TerminalRenderableNode` (`measure(available:)`, `render(into:resolver:context:)`).
  The payload is boxed in `CustomNode`, so `Node` keeps its synthesised `Equatable` for the other 22 cases. A fallback that is itself
  custom draws nothing and measures zero, so a bad node cannot loop. **Breaking:** an exhaustive `switch` over `Node` must handle
  `.custom`. Searched every dependent of SwiftCLIKit: none has one (the `switch` walkers in two dependent tools end in
  `default:`); inside the package the three were `CellRenderer.render`, `CellRenderer.measure` and `SwiftUIRenderer.view`.
  **Interaction, the way built-in nodes already work** (SwiftGUIKit has no focus engine): a node's optional `id`; `NodeAction.custom(id:name:value:)`
  (also breaking for an exhaustive `switch` over `NodeAction`; none found); `TerminalInteractiveNode.handle(_:)`, which the app calls
  for the node it considers focused; `Node.customNode(id:)` to find it (through stacks, padding and blocks, first in document order, not
  inside fallbacks); and `SwiftUIRenderableNode` (SwiftGUIKitSwiftUI), whose view receives the app's `onAction`. Documented in
  `Documentation/SwiftGUIKit.md` ("Adding a node of your own"; its example is run by tests) and recorded as ADR-001.

- **Token resolvers consume the DesignTokens 0.6.0 `Theme`** (design note `2026-11-09_ThemeResolvers.md`).
  `TerminalTokenResolver` and `AppleTokenResolver` take a `DesignTokens.Theme` (default `.swiss`) and resolve colour roles per
  appearance and contrast level. `DesignContext.increasedContrast` is new; `.highContrast` implies it.
- The Swiss tier: `SwissTier` (rule weights 1/3/8 pt, the title rule above the title, a `GridSpec` with the named spans and
  radii), `RuleWeight`, `TitleRuleSpec`; terminal `rule(_:in:)` and `titleRule(in:)` (box-drawing glyphs, ASCII floor), Apple
  `ruleWidth(_:)`.
- `GUIColorRole.onAccent`, `.link` and `.mark` (the neutral mark grey); `GUITypeRole.display`.
- `TerminalTokenResolver.statusGlyph(_:in:)`: status carries a glyph at every colour depth, not only on the mono floor.

### Changed

- **Source-breaking renames, so no module needs a scoped import against DesignTokens** (which exports `Theme`, `ColorRole` and
  `TypeRole`): SwiftCLIKit's `Theme` is now `TerminalTheme`; SwiftGUIKit's `ColorRole` is now `GUIColorRole` and its `TypeRole`
  `GUITypeRole`. Migration: rename the types at use sites (`Theme.dark` -> `TerminalTheme.dark`, `ColorRole.accent` ->
  `GUIColorRole.accent`, `TypeRole.body` -> `GUITypeRole.body`); `ThemeLoader` keeps its name and now returns `TerminalTheme`.
  Behaviour is unchanged. DesignTokens' own `Theme`, `ColorRole` and `TypeRole` keep their names.
- Source-breaking: `TerminalTokenResolver(theme:)` takes `DesignTokens.Theme`, not SwiftCLIKit's `TerminalTheme`; exhaustive switches over
  `GUIColorRole` and `GUITypeRole` gain cases. Apple `.success`, `.destructive` and `.warning` are the theme's text-safe values as
  dynamic colours, no longer `Color.green`, `.red` and `.yellow`. `.accent` is still `Color.orange`.
- `DesignTokens` is required from 0.6.0; `SwiftGUIKitSwiftUI` and its tests depend on it.

- **swift-crypto minimum is 5.1.2** (`from: "5.1.2"`), already released on its own as 2.8.0 from the 2.7.0 line; this section carries it forward so 3.0.0 keeps it.

## [2.8.0] - 2026-11-23

### Changed
- **swift-crypto minimum is now 5.1.2** (`from: "5.1.2"`; was `"1.0.0"..<"5.0.0"`, the range swift-nio-ssh itself declared). A crypto release is usually a security fix, so the owner's rule is to stay current. **A package that depends on SwiftCLIKit 2.8.0 must itself allow swift-crypto 5.1.2 or later.** swift-nio-ssh resolves at 0.15.2 under it. This release is only that change, on top of 2.7.0: no source change, no API change. The source-breaking Theme renames on `main` are not in it and ship later as 3.0.0.

### Known (unchanged from 2.7.0)
- A fresh resolution that lets DesignTokens float to a release exporting its own `Theme` makes `SwiftGUIKit` fail to compile (`'Theme' is ambiguous`), because SwiftCLIKit 2.x defines `Theme` too. 2.7.0 was built against DesignTokens 0.2.0 and has this property; 2.8.0 does not change it. The renames that remove the clash are on `main` and ship as 3.0.0.

## [2.7.0] - 2026-11-09

### Added

- **Text areas are named for accessibility.** `TextArea` takes a `label` ("Notes") and adopts `AccessibleWidget`
  (role `.textField`, the label or "Text area", and its line count). `Node.textArea` carries the label to the native
  surface, where it is the control's accessibility label on every Apple platform; an unnamed area is "Text area"
  rather than nothing, so VoiceOver never meets an anonymous editor.

### Changed

- `Node.textArea` has a fifth associated value, `label`, defaulting to `""`: constructing the case is unchanged, but a
  pattern that binds its values by position (`case let .textArea(a, b, c, d)`) needs a fifth binding. No consumer in
  the workspace does (two applications, a review UI and a dashboard, render through `SwiftUIRenderer`).

## [2.6.1] - 2026-11-09

### Fixed

- **watchOS wheel pickers** (tabs and dropdown) drew as a sliver with their value clipped: inside a stack a wheel is
  offered no height. They are now 64 pt tall on watchOS. Seen and checked on a 46 mm watch simulator.
- **tvOS accessibility labels:** a text field, a form field, the dropdown and the menu now carry an explicit
  accessibility label (the field's label or placeholder, the dropdown's label, "Menu"). On tvOS the control titles were
  not read as labels, so VoiceOver could not name them and label-driven automation could not find them. A text area
  has no label in the scene model and still has none.

### Verified

- The GUI kit's 128 tests pass on a watchOS simulator (Apple Watch Series 12, watchOS 27.2), as on tvOS and macOS.
  A scene of every node kind renders on the watch, and a tapped tree row emits `.nodeSelected`.

## [2.6.0] - 2026-11-09

### Added

- **watchOS 10 and tvOS 17.** The package declares both, and every library target builds for them, simulator and
  device. `SwiftGUIKitSwiftUI` renders the whole scene on a watch and a TV; where SwiftUI lacks a control there, the
  renderer uses the platform's own (proposal `SwiftGUIKit watchOS and tvOS Design Proposal.md`):
  - trees are an indented list of the visible rows, honouring the scene's `expanded` set as the terminal does;
  - list, tree and (on tvOS) table rows are buttons, so the Siri Remote can focus and choose them;
  - a menu on watchOS is a column of buttons; tabs and dropdowns on watchOS use the wheel picker;
  - a text area is a text field that grows with its text; form fields use the platform's default style.
  macOS, iOS and visionOS render as before.
- A `SwiftGUIKit-AllPlatforms` shared scheme that builds and tests only the GUI kit, so its tests run on a watch or TV
  simulator (the package-wide scheme also builds the macOS-only dashboard app).

### Fixed

- `TerminalFormatter.formatNumber`'s compact form (`1.2M`, `5.0T`) did not compile for a physical Apple Watch, whose
  `Int` is 32 bits (`1_000_000_000_000` overflows it), and would have trapped converting any magnitude above about
  2.1e9. It now works in `Int64`. Found by the first device build for watchOS.

### Changed

- **The accent now comes from the shared `DesignTokens` package** (public, `from: "0.2.0"` over HTTPS, a new
  dependency of `SwiftGUIKit`; Foundation-only, so it is not expected to affect Linux; untested). One accent decision, Apple
  system orange, now reaches the terminal and Apple resolvers.
  - `TerminalTokenResolver`: `.accent` was `Theme.primary` (dark theme: its own tint) and is now
    `ColorToken.accent` as truecolor: `#FF9230` for dark, `#FF8D28` for light, downsampled through the
    existing colour negotiation (256-colour `209` dark / `208` light; 16-colour yellow; mono floor
    unchanged, bold on default). High-contrast and system appearances resolve as dark. Status roles,
    their glyph prefixes, and every other role are unchanged.
  - `AppleTokenResolver`: `.accent` was `Color.accentColor` (the person's system accent, usually blue)
    and is now `Color.orange`. Custom system accents are deliberately not detected; how to tell macOS's
    "multicolor" from an explicit blue is unverified.
  - **Behaviour change** for callers that relied on `.accent` following the theme or the person's
    system accent.
  - `DesignTokens` 0.2.0 measured the dark `success` and `destructive` values (`#30D158`, `#FF4245`),
    so none is unmeasured now. The terminal resolver still takes those two from the `Theme`; reading
    them from the package is not done. Still absent upstream: increased-contrast values and a dark
    diverging ramp (not measurable from a CLI, so not invented).
  - A test asserts the terminal accent equals the `DesignTokens` value in both appearances.
- Proposal `project/plans/proposals/2026-11-08_SwissTierSwiftGUIKit.md`: what a Swiss tier in
  SwiftGUIKit should hold (rule weights, grid, display register) and how it reads `DesignTokens`.
  No code.

### Added

- **Terminal background detection, Phase 1 (pure code, no terminal I/O).** `TerminalRGB`,
  `OSCColorReply.parse(_:)` (OSC 10/11 replies, 1 to 4 hex digits per channel, BEL or ST),
  `ColorFGBG.parse(_:)`, `ContrastFit.fit(_:against:target:)` (hue-preserving WCAG fit in OKLCH),
  `StatusCollision.collides(foreground:status:)`, and `TerminalColors.resolve(environment:queried:)`
  with `SWIFTCLIKIT_BACKGROUND` / `SWIFTCLIKIT_FOREGROUND` overrides. Nothing is wired into
  `DesignContext` or `TerminalTokenResolver` yet (Phase 4). See
  `project/plans/proposals/2026-11-07_TerminalBackgroundDetection.md`.

## [2.5.1] - 2026-10-27

### Fixed

- **The macOS 26 SDK's four strict-concurrency warnings in `SwiftUIRenderer`**, known since 2.2.1.
  `view(for:onAction:)` called SwiftUI's main-actor `List` initializers from a nonisolated
  context. The list and tree are now private views that build their `List` in `body`, which runs
  on the main actor. `view(for:onAction:)` keeps its signature and stays callable from any
  context, so the `@MainActor` source break once considered isn't needed.
- **A 2.5.0 test that failed under load.** "A cancellation after a key has begun still returns
  the whole key" waited a fixed 20 ms for the read to begin. Under a clean build's load the read
  hadn't started, so the cancellation came between keys and ended the wait, which is the designed
  behaviour. The test now waits until the reader has taken the bytes. 25 runs under eight
  CPU-bound processes all passed.

## [2.5.0] - 2026-10-27

### Added

- **`KeyReader.nextKey() async -> Key?`**, and `RealBackend.nextKey()` through it: a local
  terminal's read that waits on the reader's own queue rather than a cooperative thread, and
  returns `nil` when the waiting task is cancelled. It waits with `poll(2)` on the terminal and a
  wake pipe the cancellation handler writes to. Each call has its own cancellation, so a wake
  meant for an earlier call can't end a later one, and a cancellation ends a wait, never a key:
  once a key's first byte has been read, the whole key is returned.
- **`KeyReader.escapeTimeout`** (50 ms): with `nextKey()`, a lone Escape is `.escape` once this
  passes with no following byte. `readKey()` is unchanged.

### Fixed

- `RealBackend.nextKey()` used the protocol default, `readKey()`, which blocks a thread in
  `read(2)` and ignores cancellation; and after a lone Escape it waited for the next key. Found
  while building swift-cli-kit-auth 0.4, which watches for Ctrl-C while a device sign-in waits
  for approval: the watcher would have held the sign-in open after approval until a key was
  pressed, and taken that key.

## [2.4.0] - 2026-10-26

### Added

- **`SSHServer.listen(sessionHandler:) -> SSHListener`**: starts the server and returns at once.
  `SSHListener.port` is the port bound (the system's choice when asked for 0); `close()` stops
  the server and may be called more than once; `waitUntilClosed()` returns when it has closed.
  The listener owns the server's event loops and shuts them down. `start(sessionHandler:)` is now
  `listen` followed by `waitUntilClosed()`, with the same refusals and startup warnings.
  Found while building swift-cli-kit-auth, whose over-the-wire tests had to reach the internal
  `bindListener` through `@testable`. `bindListener` stays internal: its signature carries NIO
  types, which SwiftCLIKitSSH's public API doesn't.
- **`ANSICodes.eraseLine`** (CSI 2K): erases the line the cursor is on.

## [2.3.0] - 2026-10-25

SSH sessions read keys. Until now an SSH app could only draw: `SSHBackend.readKey()` was a
placeholder that returned `nil`, and the bytes a client typed were never read.

### Added

- **`TerminalBackend.nextKey() async -> Key?`**: the next key, waiting without blocking a thread
  where the backend can. It's a protocol requirement with a default that calls `readKey()`, so
  every existing conformer compiles unchanged.
- **SSH key input.** `SSHBackend.nextKey()` waits for the client's next key and returns `nil` once
  the channel closes; `readKey()` returns a key that has arrived, or `nil` without waiting.
  - Bytes are decoded as `KeyReader` decodes a terminal's, so a key split across SSH packets
    arrives whole.
  - `SSHBackend.maxQueuedKeys` (4096) bounds the keys held while a session isn't reading; more
    are dropped.
  - `SSHBackend.finishInput()` ends input. The channel handler calls it when the channel goes
    inactive, so a session waiting for a key is released.
  - `SSHBackend.init` gains `maxPasteBytes:` (defaulted).
- **`KeyDecoder`**: `KeyReader`'s decoding, fed a byte at a time (`feed(_:)`, `finish()`,
  `isFinished`), for input pushed to you in pieces. `KeyReader` reads through it, so both paths
  decode identically. Before `KeyReader` moved onto it, it was checked against the old reader
  on every single byte, 60 fixtures, every truncation and every pair of them, and the paste
  budget's exact boundary; five planted mutants were all caught.
- **`TestBackend.nextKey()`, `endInput()` and `isAwaitingKey`**, so code that reads keys can be
  tested headless, injecting a key once the code under test is reading.

### Changed

- **CSI parameters and SGR mouse reports are capped at 64 bytes.** `KeyReader` collected them
  until a final byte with no limit. That was harmless from a local terminal, but over SSH the
  client chooses those bytes. Past the cap, bytes are discarded through the final byte, which
  decodes as `.unknown(0x1B)`.
- `SSHBackend.init` no longer throws. `throws` stays in the signature and
  `SSHBackend.Error.continuationUnavailable` stays in the API, so existing `try` and `catch`
  compile.

### Fixed

- Every byte an SSH client sent was held in an `AsyncStream` nothing read, for the life of the
  session.

### Known limitations

- `RealBackend` uses the default `nextKey()`, which calls the blocking `readKey()` and so holds a
  thread while it waits for the terminal.
- The macOS 26 SDK `SwiftUIRenderer` warnings listed under 2.2.1 remain.
- Post-quantum key exchange moves to 2.4.0.

## [2.2.1] - 2026-10-25

### Fixed

- **`TestBackend.submitRender(_:)` is public.** `renderHistory` and `currentBuffer` were public,
  but the only way to fill them was internal, and nothing in the library called it: its doc
  said the `App` runtime did, and `App` takes no backend. Outside this module a `TestBackend`'s
  render history was always empty. A consumer's test now renders a frame and records it.
  The 2.2.0 gate cleanup dropped the `// LIVE:` marker that had hidden this, and
  quality-gate-swift's newer unreachable check failed the public 2.2.0 CI run on it; the
  locally installed gate predated that check.

### Known limitations

- Built against the macOS 26 SDK (CI's Xcode 26.6), `SwiftUIRenderer.view(for:onAction:)` draws
  four strict-concurrency warnings: it is nonisolated and calls SwiftUI `List` initializers that
  SDK marks `@MainActor`. The macOS 27 SDK doesn't flag these calls. Marking the method
  `@MainActor` would break callers outside the main actor, so it is not done in a patch release.
  These warnings were already present in 2.1.3's CI runs.

## [2.2.0] - 2026-10-24

The sign-in seam: who connected over SSH, an asynchronous verifier for an identity layer, and
the password-path fixes from the sign-in proposal's §3a.

### Added

- **`SSHSession.clientIdentity`**: who the server admitted on the connection, and with what.
  `SSHClientIdentity` holds the username and its `Evidence`: `none`, `password` (recorded as
  accepted, never kept), `publicKey(openSSH:)`, or `certificate(_:openSSH:)` with an
  `SSHCertificateSummary` (key ID, principals, validity window, signing CA). An app can keep its
  own allow-list, or hand the evidence to an identity layer. `Evidence` is a struct with static
  members so kinds can be added without breaking an exhaustive `switch`.
- **`AuthMode.verifier(any SSHClientVerifier)`**, the asynchronous seam for an identity layer.
  A verifier's `verify(_:)` receives an `SSHAuthenticationAttempt` (username, evidence, and the
  password for a password attempt, which is never kept and never appears in the attempt's
  description or `Mirror`), and returns an `SSHVerdict`: `.refuse`, `.admit`, or
  `.admit(attaching:)`, whose value every session on the connection carries as
  `SSHSession.verification`. It runs off the event loop, offers only the
  `SSHVerificationMethods` it names, and its refusals count towards `maxAuthAttempts`. The
  `.password` closure can't call an async resolver such as swift-identity's `Authenticator`
  without blocking a thread, and has nowhere to put what it resolved; this can do both.
- **`SSHConfiguration.maxAuthAttempts`** (default 6, OpenSSH's `MaxAuthTries` default): after
  that many failed password or public-key attempts the server closes the connection, and an
  attempt past the cap is refused without reaching the validator. Attempts are counted as they
  arrive, so parallel requests can't overrun it. The `none` probe doesn't count. This bounds
  guessing per connection; the per-account limit belongs to the identity layer behind the
  validator.
- Each connection now gets its own authenticator, which remembers whom it admitted. Before,
  one was shared by every connection on the server.
- **Bracketed paste.** `KeyReader` recognizes `ESC [ 200 ~` … `ESC [ 201 ~` and returns
  the whole paste as one `Key.paste(String)`. The body is decoded as UTF-8 in one pass, so
  multi-byte characters survive, and newlines, `ESC` and control bytes inside a paste are
  content rather than keys; a paste spanning several reads still arrives whole. Enable it
  with the new `ANSICodes.enableBracketedPaste` (`ESC[?2004h`) and turn it off with
  `ANSICodes.disableBracketedPaste` before restoring the terminal. (Auth proposal §3a fix 3,
  rows P11a/P11b.)
- `KeyReader.init(terminal:maxPasteBytes:)`, `KeyReader.maxPasteBytes` and
  `KeyReader.defaultMaxPasteBytes` (1 MiB). A paste over the cap, or one that is not valid
  UTF-8, is read through its end marker and refused as `.unknown(0x1B)` — never truncated
  and never repaired with U+FFFD. A paste cut off by EOF returns `nil`. The existing
  `KeyReader(terminal:)` call is unchanged.
- **`SecureField`**, a single-line input for passwords and other secrets, with
  `SecureFieldResult`. Each character renders as `mask` (default `•`; `nil` draws nothing)
  until revealed — `toggleReveal()`, `setRevealed(_:)`, or a caller-bound `revealKey`
  (P12). Editing works on whole `Character`s, widths come from `UnicodeWidth`, there is no
  length cap and nothing is truncated (P7), and a `Key.paste` is inserted whole (P11a/b).
  `SecureFieldResult` carries no text. `description`, `debugDescription`, `Mirror` and
  `dump` show neither the secret nor its length; `consume()` returns the value and empties
  the field, `clear()` discards it.
- `LineEditor` (and so `TextField`) inserts a `Key.paste` at the cursor, and `TextArea` inserts
  it whole across lines: CR, LF and CRLF in a paste all become line breaks, since terminals
  usually send a pasted newline as CR.

### Changed

- **Source-level: `SSHConfiguration.AuthMode` has a new case, `.verifier`.** A `switch` over
  `AuthMode` with no `default:` stops compiling until it handles it, as with `Key.paste`
  below. Both are cases callers rarely switch over; SemVer would put them in a major release,
  and this release takes the 2.x line's precedent of adding enum cases in a minor one.
- **swift-nio-ssh 0.15.0 is the minimum** (was 0.9.0; 0.13.0 was resolved). 0.14.0 fixes a crash
  on a bare LF as the client's first byte, 0.14.1 rejects oversized ECDSA signature integers, and
  0.15.0 bounds buffered state and the number of authentication messages a client may send.
- **Source-level: `Key` has a new case, `.paste(String)`.** `Key` is a public enum and the
  package does not build with library evolution, so a `switch` over `Key` with no
  `default:` stops compiling until it handles `.paste`. Every switch in
  this package already had a `default:`; add one, or a `.paste` case, to yours. Binary and
  behaviour are otherwise unchanged: a terminal sends paste markers only after
  `enableBracketedPaste` is written.
- `TextField` and `SecureField` share one internal drawing routine for the label and box.
  `TextField` content now draws into a clipped area, so wide text can no longer overwrite
  the box's right border, and the box starts after the label's display width rather than
  its `Character` count (they differ only for wide labels, such as CJK).

### Fixed

- The guide's key-reading example matched `.f(let n)`, which doesn't exist; it's
  `.functionKey(let n)`.
- **A password validator no longer runs on the connection's event loop.** It ran inline, so a
  validator using a strong KDF (600,000-round PBKDF2, Argon2id) stalled every other connection
  that loop served for as long as it worked, which pushed callers towards weak ones. It now runs
  on `NIOThreadPool.singleton`, and NIOSSH is answered when it finishes. The `.password` closure's
  signature is unchanged. If the pool can't take the work, the attempt is refused.

### Known limitations

- **SSH key exchange is not post-quantum**, and the docs now say so (`SSHServer`, README, guide).
  swift-nio-ssh offers only classical key exchange and doesn't let one be added (0.15.0); a
  recorded session could be decrypted later, passwords included. Put the app behind OpenSSH or
  TLS where that matters. Post-quantum key exchange is planned for 2.3.0.
- **SSH certificates can't be used to sign in yet.** swift-nio-ssh's server parses user
  authentication only for plain Ed25519 and ECDSA keys and refuses a certificate before
  SwiftCLIKit sees it (0.15.0 and main, checked 2026-10-24). Certificate evidence is in the API
  so it arrives without a change once upstream accepts them; a test pins today's refusal.

### Quality

- **The quality gate's unvalidated suppressions are gone: 43 → 0 suppressed, 21 → 0
  baselined, 3 → 0 config overrides.** What remains is 6 acknowledgements whose reasons the gate
  validates (`// Justification:`, `// SAFETY:`, `// silent:`).
- **Floating-point values no longer trap when converted to `Int`.** The 21 baselined findings
  were real crashes reachable from public API with a NaN, an infinity or a value past `Int`'s
  range: `TerminalFormatter.formatNumber` in a narrow column, `Formatting.duration` /
  `elapsed` / `rate`, `GaugeGeometry`, `SparklineGeometry`, `InlineSparkline` and
  `BarChartRenderer` given a NaN point, a bar labelled with a NaN or infinite value, and the
  dashboard's pass-rate percentage. A NaN point now draws empty, a duration is capped at
  9e18 s, and a value with no short form is written as Swift writes it (`nan`, `inf`,
  `1e+300`). Output for finite, in-range values is unchanged.
- **Failures that `try?` discarded are now logged** (os.Logger, privacy-annotated): a snapshot
  golden file that can't be written, a session record that can't be decoded or encoded.
  `ANSIStringMetrics` strips escapes with a scanner rather than an `NSRegularExpression`, so
  there is no `try?` left there; it removes exactly what the regex did.
- **34 `// LIVE:` markers removed.** 32 hid nothing; the other two hid dead internal code
  (`Color.nearestANSI8`, `CSSSyntaxTokenizer.atRules`), now deleted.
- **The examples target is audited by everything except one rule.** Its unguarded
  conversions, unseeded randomness (the generator is now injected from `@main`), silent
  `catch`/`try?` and dead members are fixed. It stays in `excludePatterns` only because its
  `print()` calls are terminal output and `logging.print-statement` has no per-target CLI
  mode.


## [2.1.3] - 2026-10-20

A security fix, released as a patch. It adds one public type, `SSHServer.HostKeyError`, which
SemVer would place in a minor release; it ships here because the fix should not wait for
2.2.0, and the type exists only to report the fix's refusals.

### Security

- **`HostKeySource.filePath` is enforced.** `SSHServer` generated a fresh Ed25519 host key on
  every start whichever source was named, so a server presented a new identity each time it
  restarted. Its clients could not tell it from an impersonator, and users learned to accept
  the changed-key warning that exists to catch one — the opening a machine-in-the-middle needs
  to collect the passwords sent to the server. `.filePath` now loads the named key: an
  unencrypted Ed25519 key in OpenSSH's format, as `ssh-keygen -t ed25519 -N ""` writes it.

### Changed

- **A host key file that cannot be used stops the server.** `start` throws the new
  `SSHServer.HostKeyError` before listening when the file is missing or unreadable, readable
  by other users (OpenSSH's rule; `chmod 600` it), passphrase-protected, of a type other than
  `ssh-ed25519`, or internally inconsistent. Code that passed `.filePath` with a path that
  did not hold a usable key used to start with an ephemeral key; it now fails, which is the
  point — there is no fallback.
- **A server bound beyond loopback with `.generateEphemeral` logs a warning** at startup,
  as one with `authMode: .none` already does.
- `SwiftCLIKitSSH` names `swift-crypto` in the manifest, to build a key from the file. It was
  already resolved and linked through `swift-nio-ssh`; nothing new is downloaded.

## [2.1.2] - 2026-10-20

No public API changes.

### Fixed

- **A progress bar with a NaN ratio no longer stops the process.** `ProgressBarLayout`
  clamped `current / total` with `min(max(_, 0), 1)`, which does not remove NaN, then
  converted it with `Int(ratio * 100)`, which traps on NaN. A NaN `current`, or an
  infinite `current` over an infinite `total`, crashed `ProgressBar.render` and
  SwiftGUIKit's `CellRenderer`. Those inputs now resolve to the zero-total fallback —
  no bar, and `"0%"` when a percentage is shown. Found by the `fallback` rule in
  quality-gate `d7b2bbf`; the 3.5.0 binary used locally did not report it.
- **The Quality Gate workflow reaches the corpus over the deploy key.** It passed
  `corpus-token: ${{ secrets.CORPUS_PUSH_TOKEN }}`, an input the reusable workflow has
  deprecated, and the public repository had no secret by that name, so the corpus
  checkout failed with "no corpus credential was supplied". It now passes
  `corpus-deploy-key: ${{ secrets.CORPUS_DEPLOY_KEY }}`, as every other caller does.

## [2.1.1] - 2026-10-20

No code changes.

### Fixed

- **The Quality Gate workflow starts again.** It granted `permissions: contents: read`,
  but the reusable workflow it calls in `jpurnell/quality-gate-swift` requests
  `issues: write`. A called workflow cannot hold more than its caller grants, so GitHub
  rejected every run with `startup_failure` before any job began. The caller now grants
  `contents: read` and `issues: write`. The reusable workflow is referenced at `@main`,
  so a future permission it adds will break the caller the same way.
- **The install snippets name the public repository, and it resolves.** The README and
  `SwiftCLIKitGuide.md` name `github.com/jpurnell/swift-cli-kit.git` with
  `from: "2.1.0"` and `.product(name: "SwiftCLIKit", package: "swift-cli-kit")` — the
  package identity follows the URL, so the guide's bare `"SwiftCLIKit"` dependency is
  now an explicit product reference.

  This reverses an unreleased change made on 2026-10-09, which pointed both snippets
  at the private development repository because the public repository held only v1.4.1
  and v1.4.2. That was true when it was written and stopped being true the same
  afternoon, when v2.0.0 and v2.1.0 were exported to the public repository. A public
  README naming a repository its readers cannot open was the wrong fix to keep.
- `SwiftCLIKitGuide.md` paired `platforms: [.macOS(.v14)]` with `from: "1.0.0"`, which
  resolves to 1.4.0 — a release whose floor is macOS 15. It says `from: "2.1.0"`.

## [2.1.0] - 2026-10-06

A minor after 2.0.0 — a lower floor takes nothing away from
anyone already on macOS 15, and no public API changes.

### Changed

- **The platform floor is macOS 14 and iOS 17**, down from macOS 15 and iOS 18. The
  deployment host is capped at macOS 14.8.9, and a binary built against the old floor did
  not fail to compile for it — it failed to launch on it:
  `dyld: Library not loaded: /usr/lib/swift/libswiftSynchronization.dylib`. Every package
  that depends on this one inherited the floor, so the server binaries downstream could not
  be deployed at all.
- **visionOS 1 is declared.** It was the implicit floor already and every library target
  builds for it; the manifest now says so.
- **`Synchronization` is no longer imported anywhere.** `Mutex` was the only thing keeping
  the libraries on macOS 15. Its ten uses across nine files in `SwiftCLIKit` and `SwiftCLIKitSSH` now go
  through one package-internal type, `LockedState`, which is `OSAllocatedUnfairLock` on
  Apple platforms (macOS 13, iOS 16) and a `pthread_mutex_t` elsewhere. On Apple platforms
  that is the same `os_unfair_lock` `Mutex` wrapped, so locking behaviour is unchanged,
  including that it is not recursive. `BufferRef`, `RawTerminal`, `AlternateScreen`,
  `StatusArea`, `TestBackend`, `RealBackend`, `SSHBackend`, `ResizeToken` and
  `SnapshotTesting` are `Sendable` exactly as before, with no `@unchecked`.
- `swiftclikit-examples` now depends on `swift-atomics` for the one `Atomic<Bool>` it used
  — the flag its SIGINT handler raises. That stays an atomic rather than becoming a lock
  because a signal handler that takes a lock the interrupted thread already holds traps.
  `swift-atomics` was already in the graph through `swift-nio`; no library product links
  it, and `Package.resolved` is unchanged.

### Added

- A test that reads the declared macOS floor from `Package.swift` and fails if any file
  under `Sources/` imports `Synchronization` while that floor is below 15. The compiler
  only catches this when building for the lower target, which a newer development machine
  does not do by default.

### Not changed

- tvOS and watchOS remain undeclared. `SwiftCLIKit`, `SwiftCLIKitSSH`, `SwiftGUIKit` and
  `QualityGateDashboard` build for tvOS 17 and watchOS 10; `SwiftGUIKitSwiftUI` does not,
  because it uses SwiftUI views those platforms do not have (`OutlineGroup`, `TextEditor`,
  segmented pickers). That is a porting job, not a floor.
- The non-Apple `LockedState` path is exercised on macOS by building with
  `-DSWIFTCLIKIT_PTHREAD_LOCK`; it has not been built on Linux, which has no CI here.

## [2.0.0] - 2026-10-03

A major version, because `SSHServer()` and `SSHConfiguration()` no longer compile. That is
the point: both used to produce an SSH server on every interface that authenticated nobody,
and neither said so. Only `SwiftCLIKitSSH` breaks; `SwiftCLIKit`, `SwiftGUIKit` and the
dashboard targets are source-compatible with 1.4.0.

### Security — breaking

- **`SSHServer` bound every interface by default.** `host` defaulted to `"0.0.0.0"`. It now
  defaults to `SSHServer.loopbackHost` (`"127.0.0.1"`); a wider bind is an argument somebody
  wrote. The startup log reports the address the channel is bound to rather than the one
  requested.
- **`SSHConfiguration.authMode` defaulted to `.none`.** It is now a required argument of
  `SSHConfiguration.init(maxConnections:idleTimeout:authMode:)`, and `SSHServer.init`'s
  `configuration` is required with it. `.none` still exists; it has to be written.
- **`authMode` was never enforced.** `SSHServer.start` installed a delegate that accepted
  every request and did not read `configuration.authMode`, so a server configured with
  `.password { … }` or `.publicKey` admitted every client, validator uncalled. The mode is
  now what decides: `.password` admits a password its validator accepts and nothing else,
  `.publicKey` admits a public-key request and nothing else, `.none` admits everything.
  Only the methods a mode can admit are offered to the client. A server in `.none` logs a
  warning when it starts.

### Added

- `SSHServer.loopbackHost`.
- `SSHConfiguration.AuthMode.authenticatesClients` — `false` only for `.none`.

### Migration from 1.x

| 1.x | 2.0 |
|---|---|
| `SSHConfiguration()` | `SSHConfiguration(authMode: .none)` — the same behaviour, now stated. Prefer `.password { … }` or `.publicKey`. |
| `SSHConfiguration(maxConnections: 32)` | `SSHConfiguration(maxConnections: 32, authMode: …)` |
| `SSHServer()` / `SSHServer(port: 2222)` | `SSHServer(port: 2222, configuration: SSHConfiguration(authMode: …))` |
| relied on the server being reachable from other machines | add `host: "0.0.0.0"` (or a specific interface address) |

Two behaviour changes need no source edit and are easy to miss:

- A call that already passed `authMode: .password { … }` or `.publicKey` compiled against 1.x
  and was **not** being authenticated. Under 2.0 it is. Clients that connected with no
  credential, or the wrong one, are now refused.
- A call that passed no `host` now listens on loopback only.

Still not enforced, and unchanged by this release: `maxConnections`, `idleTimeout`, and
`HostKeySource.filePath` (an ephemeral key is generated whichever source is named).

### Changed

- The session-replay test sandbox checks containment by path components; its `deinit` would
  otherwise have removed any directory whose path began with the sandbox root's.


### Changed

- Four `// SECURITY:` acknowledgements now say what was decided, ahead of the quality gate requiring a
  reason of at least eight words on every one.

### Fixed
- **`TerminalFormatter.formatDate` named the wrong year when it fell back to year-only.** The
  medium and short styles were formatted in the requested locale, but the last-resort year came
  from `Calendar.current` — the calendar of whatever machine ran it. Asking for
  `ja_JP@calendar=japanese` at width 2 returned `19` (a truncated Gregorian `1970`) instead of
  `45` (Shōwa 45). The fallback now uses the requested locale's calendar and the formatter's
  time zone, so all three widths describe the same date.

### Changed
- `SessionReplayTests` and `LocalizationTests` moved from XCTest to Swift Testing, the last two
  files that had not. `SessionRecorderTests` keeps its per-test sandbox directory through
  `init`/`deinit`, and creating it now fails the test instead of being swallowed by `try?`.
  Snapshot counts are `#require`d before the snapshots are indexed.

## [1.4.0] - 2026-09-17

Cut, rather than moving a tag again. `v1.3.1` has pointed at three different revisions —
`d15c8819`, then `c11bc235`, then `b69bf73c` — and `d15c8819` is now reachable from no ref at
all. SwiftPM records the revision it first saw for a version in a machine-global
trust-on-first-use database and refuses a later mismatch, so every consumer that had ever
resolved `1.3.1` was blocked, on every machine, with no defect in either package.

The rule that follows: a published version tag is immutable. Correcting a release means
publishing the next one, because the alternative is per-machine surgery on a security database
that exists precisely to notice what was done.

The release also takes the package to 0 errors / 0 warnings, which it was not when the tag
moved.

### Fixed
- **Two focus assertions asserted nothing when they mattered most.**
  `#expect(current == nil || fm.focusOrder.contains(current ?? ""))` passes when `focused` is
  nil — which is the failure the test was written to catch — and the `?? ""` fallback asserts a
  missing value as if it were present. The test's setup is fully determined: a retained index
  of 1 into a shrunk `["a", "c"]` is `"c"`, and `focusNext` from there wraps to `"a"`. Both are
  now asserted by value, which is what the disjunction was hiding.
- Three `TextField` fixtures were `var` without ever being mutated. The two that *do* call a
  mutating member stay `var` — the compiler distinguishes them, so the reader does not have to.
- **The three time-formatting tests could return past their own fixture.** Each opened
  with two `guard ... else { return }` binds — `TimeZone(identifier: "UTC")` and
  `Calendar.date(from:)` — which the `test-quality` checker reports as
  `unasserted-optional-unwrap`. Neither can return nil for a fully specified Gregorian
  component set, so nothing was in fact being guarded against; had either done so, the
  test would have reported success having asserted nothing. Both binds move into one
  `utcInstant(hour:minute:second:)` helper built on `try #require`, which also collapses
  a fixture that was triplicated across the three tests down to a single definition.
- **Every `## Usage` example compiles.** 50 `doc-comment-code` errors across 36
  files — the largest count in the fleet — surfaced when that checker briefly
  entered the default set upstream. They had been wrong for as long as they
  existed.

  Thirteen were one template: every widget's example called
  `render(into: &frame)` without a frame. One binding, applied thirteen times.

  The framework examples referenced model and message types a *consumer* defines
  — `MyModel`, `CounterModel`, `Msg` — so each fence now declares the small types
  it needs, which documents what you have to supply. `App` and `Component` also
  needed their generic parameters spelled out; with the model and message types
  only appearing inside closures, `Message` could not be inferred.

  Three were documented APIs that do not exist as written: `Frame(bufferRef:)` is
  internal, so the example used an initialiser a caller cannot call; `PixelData`'s
  initialiser is failable and three fences treated it as if it were not; and
  `SSHBackend`'s is throwing.

  Two fences used a literal `...` as a stand-in for omitted values, which Swift
  parses as an operator applied to nothing.

### Added
- `StandardInput` — bounded reads of a piped payload, with an explicit byte ceiling and
  `EINTR` retry, for CLIs that take their input on stdin.
- Inline gauge and sparkline widgets
- Formatting utilities (elapsed, duration, bytes, time, rate)
- Accessibility `reduceMotion` support in animations
- `SSHBackend(isInteractive:)` — non-interactive `exec` sessions (no PTY) now
  suppress cursor/screen-control escapes, the SSH analog of an `isatty` check,
  so captured output stays clean.
- `SSHSessionRequestState` — folds a session's SSH channel requests
  (`pty-req`, `window-change`, `shell`, `exec`) into interactivity, terminal
  size, and requested program. `isInteractive` tracks PTY allocation exactly, so
  `ssh -tt host cmd` is interactive while `ssh -T host` is not.
- `SSHServer` now spawns a per-connection session channel handler (previously the
  child-channel initializer was a stub): it threads negotiated PTY state into
  `SSHBackend(isInteractive:)`, forwards inbound channel bytes to the backend's
  input stream, writes backend output back to the SSH channel, and invokes the
  server's session handler for `shell`/`exec` requests.

### Fixed
- **`AlternateScreen` no longer corrupts redirected output.** It wrote `ESC[?1049h` on
  init and `ESC[?1049l` on deinit unconditionally, straight to the file descriptor. Piped
  or redirected, those bytes arrive as literal escape text in whatever reads the output.
  Switching buffers is now a no-op on a non-terminal descriptor, `isActive` reports it, and
  `deinit` only restores a screen this instance actually switched. `init` takes an
  `isTerminal` predicate defaulting to `isatty` — supplied by tests driving a pipe, and by
  callers that have already resolved the question. Source-compatible: every existing call
  site uses the default.
- `StandardInput.readAll(fileDescriptor:limit:)` replaces `readDataToEndOfFile()` in
  `qg-dashboard` and `QGDashboardApp`. Reading a pipe to EOF is bounded in neither time nor
  memory: a writer that stays open parks the process, one that never stops exhausts it.
  Reads now come in 64 KiB chunks against an explicit ceiling (8 MiB default), retry
  `EINTR`, and surface `errno`.
- `HexColor.toANSI8` kept its channels integral. They are bytes, and `max`/`min` return an
  argument unchanged, so `maxC == r` was an exact comparison of exact values wearing a
  float-equality question it never needed to ask.
- DiffRenderer color bleed after render
- Path traversal hardening in SnapshotTesting, SessionPlayer, SessionRecorder
- Floating-point safety in PerfTracker FPS calculation
- Quality-gate cleanup: `qg-dashboard` / `QGDashboardApp` route output to
  stdout/stderr and log load failures via `os.Logger` instead of `print()`;
  guard-driven base cases added to tree/measure recursion; SwiftGUIKit's public
  design vocabulary (appearance/surface/unit enums) marked as reachable API.

## [1.3.1] - 2026-07-13

### Fixed
- SwiftGUIKit renders `.table` as a non-scrolling stack rather than a `List`,
  so tables lay out at their intrinsic height on the native surface.

## [1.3.0] - 2026-07-12

### Added
- **SwiftGUIKit** — a cross-surface UI kit layered on SwiftCLIKit: semantic
  design tokens resolved per surface by a `TokenResolver` (terminal, SwiftUI),
  a full widget catalog ported as `Node`s with terminal↔native parity, container
  nodes (stacks, padding, Block), intrinsic sizing (`measure` + `SizeConstraint.fit`),
  and resolvers that honor density, pointer, and high-contrast appearance.
- **QualityGateDashboard** — one scene rendered to two surfaces (terminal and
  SwiftUI), including the IJS portfolio and per-project detail scenes.
- **QGDashboardApp** — a native SwiftUI window for the gate dashboard, with
  `--watch` auto-refresh and a headless `--render` PNG mode for CI.
- **qg-dashboard** — a runnable terminal executable for the gate dashboard.

## [1.2.0] - 2026-07-04

### Added
- `ANSIStringMetrics.elideMiddle(_:to:)` — middle elision that keeps both the
  leading text and the trailing camel-case suffix, joined by a horizontal
  ellipsis (`AppFeedbackKit` → `AppFee…Kit`). It deliberately favors preserving a
  whole trailing suffix (`Kit`, `UI`, `BASIC`) over an even split, so sibling
  module names stay distinguishable in tight columns (`HarborKit` → `Ha…Kit`,
  `HarborUI` → `Har…UI`). Width-aware (never splits a wide grapheme), ANSI-safe
  (interior escapes stripped), and returns the input unchanged when it already
  fits — giving callers an `elideMiddle(s, to: w) != s` "was this elided?" signal
  for gating a hover tooltip. TDD, 12 tests.

## [1.1.0] - 2026-07-04

### Added
- `MouseCapture` — a small state helper that tracks terminal mouse reporting and
  vends the correct enable/disable sequences, so an event loop can pause capture
  for native text selection (no Shift needed) and resume it.
- `TextReflow` — rejoins hard-wrapped terminal lines into logical, copy-ready
  text (`unwrap(_:)`, `unwrap(rendered:)`), so full-screen output can be copied
  without a newline at every wrap point.
- `ANSIStringMetrics.plainText(_:)` — public ANSI-escape stripping for extracting
  copy-ready text from rendered output.
- `Paragraph` source retention — `logicalLines`, `wrappedLines(width:)`, and
  `sourceLineMap(width:)` expose the pre-wrap text and the visual-to-source line
  mapping, enabling faithful OSC 52 copy of a rendered paragraph's true content.

### Fixed
- Guard `import os` behind `#if canImport(os)` in `Clipboard` and `SSHServer`
  (with the associated `Logger` usage) for clean cross-platform/Linux builds.

## [1.0.1] - 2025-05-15

### Fixed
- DocC symbol references for SessionPlayerError, ASCIIArt, and cross-module refs
- Floating-point safety false positives (inline non-zero literal divisors)
- Doc-lint scope limited to SwiftCLIKit target

## [1.14.0] - 2025-05-12

### Added
- Backtab (Shift-Tab) key support (CSI Z)

### Fixed
- Color.default uses .defaultColor case with SGR 39/49

## [1.12.0] - 2025-05-08

### Added
- Embedded SSH server module (SwiftCLIKitSSH)

## [1.0.0] - 2025-04-10

### Added
- Two-layer terminal abstraction (Terminal + UI)
- Cell-based rendering with CellBuffer and DiffRenderer
- Widget library: Table, List, Tree, Gauge, ProgressBar, Sparkline, BarChart, Tabs, Menu, Scrollbar, CalendarView, Block, Paragraph
- Layout system with Rect, Layout, Frame
- App/Cmd/Subscription framework with EventStream
- Input handling: Key, KeyReader, LineEditor, InputHistory, MouseEvent
- Alternate screen, cursor control, raw terminal mode
- ANSI color negotiation (truecolor, 256-color, 16-color)
- Unicode width support and ANSI string metrics
- FocusManager and Component protocol
- Snapshot testing support
- Session recording and playback
- Performance tracking
- Accessibility labels, roles, and announcements
