import SwiftUI

/// The IN-FLIGHT turn, and the plain lines under the conversation: the question above the streamed text, "Thinking…",
/// the reason line, the follow-up line and (debug builds) the stop-cause line.
///
/// ONLY this view reads `answer`, `streamingDisplay`, `pendingUserText`, `reason`, `reasonFollowUp` and
/// `stopCauseDebugLine`, so a streamed piece runs this body and nothing else of the conversation.
///
/// It renders through `CoachExchangePair` DIRECTLY, with no rating control — structurally, not by a flag. A
/// `showsRating` boolean here would be one edit away from putting a control under a half-streamed answer; the control
/// lives only in `CoachSettledRow`, which takes an `Exchange`, and an in-flight turn is not one yet.
///
/// No stack of its own: its parts flatten into the conversation's one VStack (`CoachView.conversation`), which owns the
/// spacing.
struct CoachTurnInFlight: View {
    let model: CoachModel
    /// The streamed answer changed. The screen follows it (`CoachScrollFollow`).
    let onAnswerGrew: () -> Void

    var body: some View {
        // A normal turn shows its question (`pendingUserText`) above the stream; an auto-continuation
        // (Phase 5.3c) has none, so show its streaming answer whenever a turn is running.
        if model.pendingUserText != nil || model.phase == .running {
            // `streamingDisplay` strips any memory-proposal marker so its characters never leak while
            // streaming (Build 9b); the card itself appears only once the turn settles.
            CoachExchangePair(question: model.pendingUserText ?? "",
                              answer: model.streamingDisplay, streaming: model.phase == .running)
                // On the pair, which stands from the start of the turn: the first piece is reported too, and the
                // observer adds no element and no spacing of its own.
                .onChange(of: model.answer) { onAnswerGrew() }
        }

        if model.phase == .running {
            HStack(spacing: 8) {
                ProgressView()
                Text("Thinking…").font(.subheadline).foregroundStyle(.secondary)
            }
            .accessibilityIdentifier("coachRunningIndicator")
        }

        if let reason = model.reason {
            Text(reason)
                .font(.footnote)
                .foregroundStyle(.secondary)
                .accessibilityIdentifier("coachReasonLine")
        }

        // The second plain line, AFTER the reason (Slice 1): the restored-question hint. Same style — it
        // continues the reason, it is not a new element.
        if let followUp = model.reasonFollowUp {
            Text(followUp)
                .font(.footnote)
                .foregroundStyle(.secondary)
                .accessibilityIdentifier("coachReasonFollowUpLine")
        }

        // DEBUG builds only: which limit stopped the turn just settled (`Views/CoachStopCauseDebugLine.swift`).
        #if DEBUG
        if let debugLine = model.stopCauseDebugLine {
            CoachStopCauseDebugLine(text: debugLine)
        }
        #endif
    }
}
