import SwiftUI

// MARK: - Variation sheet height measurement

/// The measured height of the logger's variation sheet content (`ActiveWorkoutView.variationSheet`).
struct SheetHeightKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}
