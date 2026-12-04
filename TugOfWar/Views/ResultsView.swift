import SwiftUI

/// Shown as a half-height sheet when a round ends. The field stays visible behind it.
struct ResultsView: View {
    let session: RoomSession
    @Environment(AppModel.self) private var app

    private var winner: Team? { session.meta?.winner.flatMap(Team.init(rawValue:)) }
    private var iWon: Bool { winner != nil && winner == session.me?.team }

    var body: some View {
        NavigationStack {
            VStack(spacing: 16) {
                Spacer(minLength: 0)
                Image(systemName: iWon ? "trophy.fill" : "flag.checkered")
                    .font(.system(size: 48))
                    .foregroundStyle(winner.map(Palette.color) ?? .secondary)
                    .symbolRenderingMode(.hierarchical)
                VStack(spacing: 4) {
                    Text(winner.map { "\($0.title) Wins" } ?? "Round Over")
                        .font(.largeTitle.bold())
                    Text(session.amParticipating
                         ? (iWon ? "Nice pull." : "Better luck next round.")
                         : "You are in the next round.")
                        .font(.body)
                        .foregroundStyle(.secondary)
                }
                .multilineTextAlignment(.center)
                Spacer(minLength: 0)
                if session.isHost {
                    VStack(spacing: 10) {
                        Button {
                            session.startRound()
                        } label: {
                            Text("Play Again").font(.headline).frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.large)
                        .disabled(!session.canStart)

                        Button("Back to Lobby") { session.backToLobby() }
                            .buttonStyle(.bordered)
                            .controlSize(.large)
                            .frame(maxWidth: .infinity)
                    }
                } else {
                    Label("Waiting for the host…", systemImage: "hourglass")
                        .foregroundStyle(.secondary)
                }
            }
            .padding(24)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Leave") { app.leaveRoom() }
                }
            }
            .navigationBarTitleDisplayMode(.inline)
        }
        .presentationDetents([.medium])
        .presentationBackgroundInteraction(.enabled(upThrough: .medium))
        .presentationDragIndicator(.hidden)
        .interactiveDismissDisabled()
    }
}
