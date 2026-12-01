// PlaygroundApp.swift
// SwiftCLIKitPlayground
//
// The playground as an App on the runtime: the first consumer of live themes and terminal colour detection together.

import SwiftCLIKit
import SwiftGUIKit

#if canImport(os)
import os
#endif

/// What the runtime tells the playground.
enum PlaygroundMessage: Sendable {
    case key(Key)
    case colors(TerminalColors)
}

/// The playground.
public enum Playground {
    static func app() -> App<PlaygroundModel, PlaygroundMessage> {
        App(
            initialModel: PlaygroundModel(),
            update: { model, message in
                switch message {
                case .key(let key):
                    return model.handle(key) == .quit ? [.quit] : []
                case .colors(let colors):
                    model.terminalColors = colors
                    return []
                }
            },
            view: { model in
                { frame in
                    CellRenderer(resolver: TerminalTokenResolver(), context: model.context).render(PlaygroundView.node(model), into: &frame)
                }
            },
            mapEvent: { event in
                switch event {
                // Ctrl-Z is left unmapped, so the runtime steps aside for it like any other program.
                case .key(.character("\u{1A}")): return nil
                case .key(let key): return .key(key)
                case .terminalColors(let colors): return .colors(colors)
                default: return nil
                }
            })
    }

    /// Runs the playground on the real terminal until the person quits.
    public static func run() async {
        do {
            try await app().run()
        } catch {
            #if canImport(os)
            Logger(subsystem: "com.swiftclikit", category: "playground").error("The playground could not start: \(error.localizedDescription, privacy: .public)")
            #endif
        }
    }
}
