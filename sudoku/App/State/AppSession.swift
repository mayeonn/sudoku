import SwiftUI

@Observable
final class AppSession {
    struct ActiveGame: Identifiable {
        let state: GameState

        var id: String { state.attemptID }
    }

    struct HomeIntent: Identifiable, Equatable {
        enum Kind: Equatable {
            case presentNewGameDifficulty
        }

        let id = UUID()
        let kind: Kind
    }

    private(set) var activeGame: ActiveGame?
    private(set) var pendingHomeIntent: HomeIntent?
    private var deferredHomeIntentKind: HomeIntent.Kind?

    func presentGame(_ state: GameState) {
        activeGame = ActiveGame(state: state)
    }

    func dismissGame() {
        activeGame = nil
    }

    /// 완료 결과에서 게임 cover를 먼저 닫고, dismissal 완료 뒤 홈이 난이도 시트를 열게 한다.
    func dismissGameRequestingNewGame() {
        deferredHomeIntentKind = .presentNewGameDifficulty
        activeGame = nil
    }

    func completeGameDismissal() {
        guard let deferredHomeIntentKind else { return }
        self.deferredHomeIntentKind = nil
        pendingHomeIntent = HomeIntent(kind: deferredHomeIntentKind)
    }

    func consumeHomeIntent(id: UUID) {
        guard pendingHomeIntent?.id == id else { return }
        pendingHomeIntent = nil
    }
}
