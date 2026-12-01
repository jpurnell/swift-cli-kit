import SwiftCLIKit

struct Model: Sendable {
    var count = 0
    var seconds = 0
}

enum Message: Sendable {
    case increment, decrement, tick, quit
}

func update(_ model: inout Model, _ message: Message) -> [Cmd<Message>] {
    switch message {
    case .increment: model.count += 1; return [.none]
    case .decrement: model.count -= 1; return [.none]
    case .tick: model.seconds += 1; return [.none]
    case .quit: return [.quit]
    }
}

func view(_ model: Model) -> (inout Frame) -> Void {
    { frame in
        frame.writeText("Count: \(model.count)", x: 0, y: 0)
        frame.writeText("Seconds: \(model.seconds)", x: 0, y: 1)
    }
}

func message(for event: Event) -> Message? {
    guard case .key(let key) = event else { return nil }
    switch key {
    case .character("+"): return .increment
    case .character("-"): return .decrement
    case .character("q"): return .quit
    default: return nil
    }
}

let app = App<Model, Message>(
    initialModel: Model(),
    update: update,
    view: view,
    // A one-second timer, for as long as the model asks for it. The key is what identifies it.
    subscriptions: { _ in [.timer(key: "clock", every: .seconds(1)) { .tick }] },
    mapEvent: message(for:))

try await app.run()
