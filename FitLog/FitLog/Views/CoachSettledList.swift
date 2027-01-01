import SwiftUI

/// Every settled exchange, oldest first (`CoachSettledRow`). Its only input is the model and it reads `thread` and
/// nothing else, so it runs when an exchange joins or changes — never for a streamed piece or a typed character.
///
/// The body is the `ForEach` itself, WITHOUT a stack of its own: it flattens into the conversation's one VStack
/// (`CoachView.conversation`), which owns the spacing, also when the thread is empty.
struct CoachSettledList: View {
    let model: CoachModel

    var body: some View {
        ForEach(model.thread) { exchange in
            CoachSettledRow(exchange: exchange, model: model)
        }
    }
}
