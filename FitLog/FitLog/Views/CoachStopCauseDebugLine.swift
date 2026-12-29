#if DEBUG
import SwiftUI

/// DEBUG BUILDS ONLY: the line under Coach's reason lines naming which limit stopped the turn just settled
/// (`CoachModel.stopCauseDebugLine`). Same style as the reason lines. A Release build holds neither this view nor its
/// texts. See `docs/features/coach.md` "The screen: states, streaming and markdown".
struct CoachStopCauseDebugLine: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.footnote)
            .foregroundStyle(.secondary)
            .accessibilityIdentifier("coachStopCauseDebugLine")
    }
}
#endif
