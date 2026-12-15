import SwiftUI

/// Settings → Coach, the first group: **Permissions** (docs/features/settings-export.md, "The Coach screen"; feature
/// "coach-health-readiness", decisions 31–35). Two switches — Workout Data and Health Data — showing the chosen
/// provider's consent records, and a footnote naming where the data goes. The logic, the words and the stores are in
/// `SettingsCoachPermissionsModel`; each switch binds through it, so turning one on only raises its alert.
struct SettingsCoachPermissionsGroup: View {
    @State private var model = SettingsCoachPermissionsModel()

    private typealias Words = SettingsCoachPermissionsModel.Words

    var body: some View {
        Section {
            Toggle(Words.workoutLabel, isOn: Binding(get: { model.isWorkoutOn },
                                                     set: { model.workoutSwitchChanged(to: $0) }))
                .accessibilityIdentifier("coachWorkoutDataToggle")
                // Each time the group comes on screen the stores are read again (the provider may have changed).
                .onAppear { model.screenAppeared() }

            Toggle(Words.healthLabel, isOn: Binding(get: { model.isHealthOn },
                                                    set: { model.healthSwitchChanged(to: $0) }))
                .accessibilityIdentifier("coachHealthDataToggle")
                // One alert for the group's three questions, attached to its row as the other groups attach theirs.
                .alert(Text(model.alertTitle),
                       isPresented: Binding(get: { model.pendingAlert != nil },
                                            set: { if !$0 { model.cancelTapped() } }),
                       presenting: model.pendingAlert) { alert in
                    Button(Words.cancel, role: .cancel) { model.cancelTapped() }
                    if alert == .turnOffHealth {
                        Button(Words.turnOff, role: .destructive) { model.turnOffTapped() }
                    } else {
                        Button(Words.allow) { model.allowTapped() }
                    }
                } message: { alert in
                    Text(model.message(of: alert))
                }
        } header: {
            Text(Words.header).accessibilityIdentifier("coachHeaderPermissions")
        } footer: {
            Text(model.footnote).accessibilityIdentifier("coachPermissionsFootnote")
        }
    }
}
