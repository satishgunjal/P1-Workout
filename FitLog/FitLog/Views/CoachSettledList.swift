import SwiftUI

/// The BUILT settled exchanges, oldest first (`CoachSettledRow`): the part of the thread that `window` gives — the newest
/// 20 when Coach opens, earlier ones as the user arrives at the top. Of the model it reads `thread` and nothing else, so
/// it runs when an exchange joins or changes and when the window does — never for a streamed piece or a typed character.
///
/// The body is the `ForEach` itself, WITHOUT a stack of its own: it flattens into the conversation's one VStack
/// (`CoachView.conversation`), which owns the spacing, also when the thread is empty.
struct CoachSettledList: View {
    let model: CoachModel
    let window: CoachThreadWindow

    var body: some View {
        ForEach(window.built(of: model.thread)) { exchange in
            CoachSettledRow(exchange: exchange, model: model)
        }
    }
}
