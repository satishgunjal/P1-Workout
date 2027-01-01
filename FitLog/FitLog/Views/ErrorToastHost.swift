import SwiftUI

/// Draws the failure messages (docs/features/settings-export.md SE1): at the TOP of the screen, directly under the status
/// bar, one under the other in the board's order, the newest lowest. Hosted in its own window (`ToastWindowManager`), so
/// it renders above presented sheets and covers. A message stays until the user taps it or its kind of action succeeds;
/// nothing here is timed. It draws nothing while the app is locked or behind the privacy cover — `board.visible` is empty
/// then — and the messages show on return.
struct ErrorToastHost: View {
    let board: FailureMessageBoard

    var body: some View {
        VStack(spacing: 8) {
            ForEach(board.visible, id: \.self) { text in
                FailureMessageRow(text: text) { board.reporter.close(text) }
                    // The window takes a touch only inside these frames.
                    .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { board.setFrame($0, of: text) }
                    .transition(.opacity)   // no move: a reported frame is where the message stands
            }
        }
        .padding(.horizontal, 16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .ignoresSafeArea(.keyboard)   // the keyboard never moves the messages
        // Keyed to the HELD messages, not the visible ones: the lock and the cover hide them at once, with no fade.
        .animation(.easeInOut(duration: 0.25), value: board.reporter.messages)
        .onChange(of: board.visible, initial: true) { board.announceNewlyVisible() }
    }
}
