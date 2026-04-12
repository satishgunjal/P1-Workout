import Foundation

enum ExerciseCatalog {
    static let all: [ExerciseDefinition] = [
        benchPress,
        squat,
        deadlift,
        overheadPress,
        pullUp,
        dip
    ]

    static func exercise(id: String) -> ExerciseDefinition? {
        all.first { $0.id == id }
    }

    // MARK: - Definitions

    private static let benchPress = ExerciseDefinition(
        id: "bench_press",
        name: "Bench Press",
        category: "upper_push",
        attributes: [
            "angle": AttributeDefinition(
                label: "Angle",
                options: ["Flat", "Incline", "Decline"],
                defaultValue: "Flat"
            ),
            "equipment": AttributeDefinition(
                label: "Equipment",
                options: ["Barbell", "Dumbbell"],
                defaultValue: "Barbell"
            )
        ],
        inputMode: "loadAndReps",
        loadKind: "external",
        defaultIncrement: 2.5,
        sortOrder: 1
    )

    private static let squat = ExerciseDefinition(
        id: "squat",
        name: "Squat",
        category: "lower",
        attributes: [
            "variation": AttributeDefinition(
                label: "Variation",
                options: ["Back Squat"],
                defaultValue: "Back Squat"
            ),
            "equipment": AttributeDefinition(
                label: "Equipment",
                options: ["Barbell"],
                defaultValue: "Barbell"
            )
        ],
        inputMode: "loadAndReps",
        loadKind: "external",
        defaultIncrement: 2.5,
        sortOrder: 2
    )

    private static let deadlift = ExerciseDefinition(
        id: "deadlift",
        name: "Deadlift",
        category: "lower",
        attributes: [
            "variation": AttributeDefinition(
                label: "Variation",
                options: ["Conventional"],
                defaultValue: "Conventional"
            ),
            "equipment": AttributeDefinition(
                label: "Equipment",
                options: ["Barbell"],
                defaultValue: "Barbell"
            )
        ],
        inputMode: "loadAndReps",
        loadKind: "external",
        defaultIncrement: 2.5,
        sortOrder: 3
    )

    private static let overheadPress = ExerciseDefinition(
        id: "overhead_press",
        name: "Overhead Press",
        category: "upper_push",
        attributes: [
            "position": AttributeDefinition(
                label: "Position",
                options: ["Standing"],
                defaultValue: "Standing"
            ),
            "equipment": AttributeDefinition(
                label: "Equipment",
                options: ["Barbell"],
                defaultValue: "Barbell"
            )
        ],
        inputMode: "loadAndReps",
        loadKind: "external",
        defaultIncrement: 2.5,
        sortOrder: 4
    )

    private static let pullUp = ExerciseDefinition(
        id: "pull_up",
        name: "Pull-up",
        category: "upper_pull",
        attributes: [
            "grip": AttributeDefinition(
                label: "Grip",
                options: ["Neutral"],
                defaultValue: "Neutral"
            )
        ],
        inputMode: "loadAndReps",
        loadKind: "externalAdded",
        defaultIncrement: 2.5,
        sortOrder: 5
    )

    private static let dip = ExerciseDefinition(
        id: "dip",
        name: "Dip",
        category: "upper_push",
        attributes: [
            "variation": AttributeDefinition(
                label: "Variation",
                options: ["Parallel Bar"],
                defaultValue: "Parallel Bar"
            )
        ],
        inputMode: "loadAndReps",
        loadKind: "externalAdded",
        defaultIncrement: 2.5,
        sortOrder: 6
    )
}
