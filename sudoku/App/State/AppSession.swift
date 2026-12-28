import SwiftUI

@Observable
final class AppSession {
    struct ActiveGame: Identifiable {
        let state: GameState
        let userID: String?

        var id: String { state.attemptID }
    }

    var isLoggedIn: Bool = false
    var userId: String? = nil
    private(set) var activeGame: ActiveGame?

    func presentGame(_ state: GameState) {
        activeGame = ActiveGame(state: state, userID: userId)
    }

    func dismissGame() {
        activeGame = nil
    }
}
