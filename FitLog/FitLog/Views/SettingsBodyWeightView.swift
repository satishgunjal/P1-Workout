import SwiftUI
import SwiftData
import UIKit

/// Settings → Body Weight (docs/features/settings-export.md, "The Settings screen"): log a weigh-in. The field's logic is
/// `BodyWeightField`, owned by `SettingsView` and handed in as a binding, so a typed number survives going back to the
/// main screen and a Units change there still converts it once. After Log the field clears, the footnote updates and
/// the screen stays open.
struct SettingsBodyWeightView: View {
    @Binding var bodyWeight: BodyWeightField
    @AppStorage(UserDefaultsKeys.displayUnit) private var displayUnit = "lbs"
    @Environment(\.modelContext) private var modelContext

    @Query(sort: \BodyweightEntry.loggedAt, order: .reverse)
    private var bodyweightEntries: [BodyweightEntry]

    var body: some View {
        List {
            Section {
                HStack(spacing: 12) {
                    TextField("0", text: Binding(get: { bodyWeight.text }, set: { bodyWeight.userTyped($0) }))
                        .keyboardType(.decimalPad)
                        .accessibilityIdentifier("bodyWeightField")
                    Text(displayUnit)
                        .foregroundStyle(.secondary)
                    Button("Log") { logWeight() }
                        .buttonStyle(.borderedProminent)
                        .disabled(!bodyWeight.canLog)
                }
            } footer: {
                VStack(alignment: .leading, spacing: 4) {
                    Text(lastLoggedText)
                    Text("Each weigh-in is added to your history.")
                }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("Body Weight")
        .navigationBarTitleDisplayMode(.inline)
    }

    // MARK: - Bodyweight logging (weigh-in log; appends a BodyweightEntry)
    //
    // Retires the old defaultBodyweightKg single-value overwrite. That key is no
    // longer read or written here (or by session start — see TodayView). The most
    // recent BodyweightEntry is now the source of truth for the start snapshot.

    private var lastLoggedText: String {
        guard let latest = bodyweightEntries.first else { return "No weight logged yet" }
        let f = DateFormatter()
        f.dateStyle = .medium
        f.timeStyle = .short
        return "Last logged: \(UnitConversion.formatWeight(latest.weightKg, unit: displayUnit)) · \(f.string(from: latest.loggedAt))"
    }

    private func logWeight() {
        guard let kg = bodyWeight.takeKilogramsToLog() else { return }
        do {
            try WriteCommandExecutor(context: modelContext).logBodyweight(BodyweightEntry(weightKg: kg, loggedAt: Date()), origin: .userUI)
            ErrorReporter.shared.succeeded(FailureText.weighInSave)
        } catch {
            print("[FitLog] ⚠️ Bodyweight log save failed: \(error)")
            ErrorReporter.shared.report(FailureText.weighInSave)
        }
        dismissKeyboard()
    }

    private func dismissKeyboard() {
        UIApplication.shared.sendAction(
            #selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil
        )
    }
}
