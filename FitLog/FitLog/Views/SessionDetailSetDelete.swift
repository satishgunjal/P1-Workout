import SwiftUI
import SwiftData

/// The set a session-detail "Delete Set?" dialog asks about: the set, its 1-based position in its card (LG4) and its
/// row's notation (`SetFormatting.notation`), so the message names exactly what the row shows.
struct SessionDetailSetDeleteTarget {
    let set: WorkoutSet
    let number: Int
    let notation: String
}

/// The "Delete Set?" dialog of the session detail's edit mode (docs/features/history.md "Editing a finished workout").
/// Shown only when the set's variation keeps another set (`FinishedWorkoutEdit.deleteQuestion` → `.set`); the last set
/// of an exercise or of the workout goes to the screen's own "Delete Exercise?" / "Delete Workout?" instead.
/// "Delete" deletes that one set through the logger's `LoggerSetWriteExecutor.make(_:for: .delete)` →
/// `WriteCommandExecutor.deleteSet`, origin `.userUI`: the variation's note stays, no other set's `orderIndex` changes,
/// and the screen stays in edit mode. A failed delete changes nothing (the executor rolls its delete back) and shows the
/// toast "Couldn't delete the set — please try again" (`FailureText.setDelete`; CLAUDE.md CRUD-failure surfacing).
/// "Cancel" deletes nothing.
struct SessionDetailSetDeleteDialog: ViewModifier {
    @Binding var target: SessionDetailSetDeleteTarget?
    @Environment(\.modelContext) private var modelContext

    func body(content: Content) -> some View {
        content.confirmationDialog(
            "Delete Set?",
            isPresented: Binding(
                get: { target != nil },
                set: { if !$0 { target = nil } }
            ),
            titleVisibility: .visible,
            presenting: target
        ) { target in
            Button("Delete", role: .destructive) { delete(target) }
            Button("Cancel", role: .cancel) { self.target = nil }
        } message: { target in
            Text(FinishedWorkoutEdit.deleteSetMessage(number: target.number, notation: target.notation))
        }
    }

    private func delete(_ target: SessionDetailSetDeleteTarget) {
        do {
            try LoggerSetWriteExecutor.make(modelContext, for: .delete).deleteSet(target.set, origin: .userUI)
            ErrorReporter.shared.succeeded(FailureText.setDelete)
        } catch {
            // The executor rolled its delete back: the set is still stored and shown; the screen stays as it was.
            print("[FitLog] ⚠️ Set delete failed: \(error)")
            ErrorReporter.shared.report(FailureText.setDelete)
        }
        self.target = nil
    }
}

extension View {
    /// Attaches the session detail's "Delete Set?" dialog, shown while `target` is non-nil.
    func sessionDetailSetDeleteDialog(target: Binding<SessionDetailSetDeleteTarget?>) -> some View {
        modifier(SessionDetailSetDeleteDialog(target: target))
    }
}
