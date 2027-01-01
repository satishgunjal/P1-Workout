import SwiftUI

/// One question-and-answer pair, shared by a settled exchange (`CoachSettledRow`) and the turn in flight
/// (`CoachTurnInFlight`). The answer is PLAIN while streaming and rendered markdown once settled — the Build J rule, so
/// partial markdown never renders half-parsed. `MarkdownText` is reused verbatim.
struct CoachExchangePair: View {
    let question: String
    let answer: String
    let streaming: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            // An auto-continuation turn (Phase 5.3c) has NO question — it was self-driven, not asked — so
            // the question bubble is shown only when there is one, never as an empty box.
            if !question.isEmpty {
                Text(question)
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .background(Color.secondary.opacity(0.12), in: RoundedRectangle(cornerRadius: 14))
            }

            if !answer.isEmpty {
                if streaming {
                    Text(answer).font(.subheadline).frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    MarkdownText(markdown: answer)
                }
            }
        }
    }
}
