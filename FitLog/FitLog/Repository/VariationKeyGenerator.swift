import Foundation

enum VariationKeyGenerator {
    static func key(exerciseID: String, attributes: [String: String]) -> String {
        guard !attributes.isEmpty else { return exerciseID }
        let segments = attributes
            .sorted { $0.key < $1.key }
            .map { "\($0.key)=\(normalizeValue($0.value))" }
        return exerciseID + "|" + segments.joined(separator: "|")
    }

    private static func normalizeValue(_ value: String) -> String {
        value.lowercased().replacingOccurrences(of: " ", with: "_")
    }
}
