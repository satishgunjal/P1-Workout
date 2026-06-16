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
        dimensions: [
            Dimension(key: "angle", label: "Angle",
                      options: ["Flat", "Incline", "Decline"], defaultValue: "Flat"),
            Dimension(key: "equipment", label: "Equipment",
                      options: ["Barbell", "Dumbbell"], defaultValue: "Barbell")
        ],
        loadType: "dumbbell-capable",
        loadKind: "external",
        defaultIncrementKg: 2.5,
        defaultRestSeconds: 120,
        sortOrder: 1
    )

    private static let squat = ExerciseDefinition(
        id: "squat",
        name: "Squat",
        category: "lower",
        dimensions: [
            Dimension(key: "bar_position", label: "Bar Position",
                      options: ["Low bar", "High bar", "Front"], defaultValue: "Low bar")
        ],
        loadType: "barbell",
        loadKind: "external",
        defaultIncrementKg: 2.5,
        defaultRestSeconds: 180,
        sortOrder: 2
    )

    private static let deadlift = ExerciseDefinition(
        id: "deadlift",
        name: "Deadlift",
        category: "lower",
        dimensions: [
            Dimension(key: "bar_type", label: "Bar Type",
                      options: ["Standard", "Trap bar"], defaultValue: "Standard")
        ],
        loadType: "barbell",
        loadKind: "external",
        defaultIncrementKg: 2.5,
        defaultRestSeconds: 180,
        sortOrder: 3
    )

    private static let overheadPress = ExerciseDefinition(
        id: "overhead_press",
        name: "Overhead Press",
        category: "upper_push",
        dimensions: [
            Dimension(key: "position", label: "Position",
                      options: ["Standing", "Seated"], defaultValue: "Standing"),
            Dimension(key: "equipment", label: "Equipment",
                      options: ["Barbell", "Dumbbell"], defaultValue: "Barbell")
        ],
        loadType: "dumbbell-capable",
        loadKind: "external",
        defaultIncrementKg: 2.5,
        defaultRestSeconds: 120,
        sortOrder: 4
    )

    private static let pullUp = ExerciseDefinition(
        id: "pull_up",
        name: "Pull-up",
        category: "upper_pull",
        dimensions: [
            Dimension(key: "grip_width", label: "Grip Width",
                      options: ["Wide", "Standard", "Narrow"], defaultValue: "Standard"),
            Dimension(key: "grip_direction", label: "Grip Direction",
                      options: ["Overhand", "Neutral", "Underhand"], defaultValue: "Neutral")
        ],
        loadType: "bodyweight",
        loadKind: "externalAdded",
        defaultIncrementKg: 2.5,
        defaultRestSeconds: 120,
        sortOrder: 5
    )

    private static let dip = ExerciseDefinition(
        id: "dip",
        name: "Dip",
        category: "upper_push",
        dimensions: [],
        loadType: "bodyweight",
        loadKind: "externalAdded",
        defaultIncrementKg: 2.5,
        defaultRestSeconds: 120,
        sortOrder: 6
    )
}
