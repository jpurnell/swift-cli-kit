# ``SwiftCLIKit``

A terminal toolkit in pure Swift: raw mode, key input, cell-based rendering, widgets, and an Elm-style app runtime that puts the terminal back however it ends.

## Overview

SwiftCLIKit has two layers you can use separately. The **foundation** is what every terminal program needs: raw mode, a key
decoder, colour and cursor control, a cell buffer and a diff renderer that writes only what changed. On top of it sits the **app
runtime**: you describe a model, how a message changes it, and how it is drawn, and ``App`` runs the loop, the timers and the
commands, handles Ctrl-C, Ctrl-Z, resize and the signals, and restores the terminal on every way out.

Start with <doc:GettingStarted>, then build a small program in <doc:BuildingACounter>, or step by step in the tutorial <doc:SwiftCLIKitTutorials>.

Everything an app does goes through a ``TerminalBackend``, so the same app runs on a real terminal (``RealBackend``), over SSH, or
on a scripted terminal in a test (``TestBackend``) with time you move by hand (``ManualClock``).

## Topics

### Essentials

- <doc:GettingStarted>
- <doc:BuildingACounter>
- <doc:SwiftCLIKitTutorials>

### Running an app

- ``App``
- ``Cmd``
- ``Subscription``
- ``Event``
- ``TerminalBackend``
- ``RealBackend``

### Testing an app

- ``TestBackend``
- ``ManualClock``

### Input

- ``Key``
- ``KeyReader``
- ``MouseEvent``

### Drawing

- ``Frame``
- ``Rect``
- ``Cell``
- ``CellBuffer``
- ``DiffRenderer``
- ``ANSICodes``

### Colour and the terminal's own colours

- ``Color``
- ``TerminalColors``
- ``TerminalTheme``
