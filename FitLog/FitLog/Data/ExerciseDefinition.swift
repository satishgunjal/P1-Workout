import Foundation

struct AttributeDefinition: Codable, Equatable {
    let label: String
    let options: [String]
    let defaultValue: String
}

struct ExerciseDefinition: Codable, Identifiable, Equatable {
    let id: String
    let name: String
    let category: String
    let attributes: [String: AttributeDefinition]
    let inputMode: String
    let loadKind: String
    let defaultIncrement: Double
    let sortOrder: Int
}
