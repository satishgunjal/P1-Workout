import Foundation

/// The default choices of an exercise's variations, for Progress and the routine's variation picker. See
/// docs/features/exercise-catalog.md "Variation keys".
enum VariationDefaults {

    /// Each dimension's key with its default value. Two dimensions can share a key — stored by an older build, or
    /// brought by a restored backup — and then the FIRST one's default is taken; it never traps.
    static func attributes(of dimensions: [Dimension]) -> [String: String] {
        Dictionary(dimensions.map { ($0.key, $0.defaultValue) }, uniquingKeysWith: { first, _ in first })
    }
}
