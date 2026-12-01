import SwiftCLIKit

struct Model: Sendable {
    var count = 0
    var seconds = 0
}

enum Message: Sendable {
    case increment, decrement, tick, quit
}
