// Lessons.swift
// SwiftCLIKitPlayground
//
// Guided steps as data: prose, the demo to show, and a check on a parameter. The playground runs them in the terminal; the same data
// can become documentation pages later.

/// What must be true for a step to count as done.
enum LessonCheck: Sendable, Equatable {
    /// The number parameter has reached at least this value.
    case parameter(String, atLeast: Double)
}

/// One step of a lesson.
struct LessonStep: Sendable, Equatable {
    let prose: String
    /// The id of the demo to show.
    let demo: String
    let check: LessonCheck
}

/// A short guided tour.
struct Lesson: Sendable, Equatable, Identifiable {
    let id: String
    let title: String
    let steps: [LessonStep]
}

enum Lessons {
    static let all: [Lesson] = [
        Lesson(id: "first-steps", title: "First steps", steps: [
            LessonStep(prose: "A Gauge draws a ratio. Press + until the value reaches 0.9.", demo: "gauge", check: .parameter("value", atLeast: 0.9)),
            LessonStep(prose: "A progress bar counts toward a total. Press + until it reaches 80.", demo: "progress", check: .parameter("current", atLeast: 80)),
            LessonStep(prose: "A list marks one item selected. Press + until the third item is.", demo: "list", check: .parameter("selected", atLeast: 2)),
        ]),
    ]
}
