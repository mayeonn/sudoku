// GameErrorMode.swift
// sudoku
//
// 판이 시작될 때 동결되는 오답 처리 정책. 이전에는 `AppSettings.ErrorMode`를
// `GameViewModel`이 별도 `private let errorMode`로 소유했다(설정이 바뀌어도 진행 중인
// 판은 시작 시점 정책을 유지해야 하므로). 6-3b는 이 소유권을 `GameState`로 옮긴다 —
// 판에 동결된 값이므로 판의 상태 타입이 갖는 것이 옳고, `GameViewModel`이 같은 개념을
// 두 곳(자신의 private let + state)에서 따로 들고 있을 이유가 없다.
//
// `AppSettings.ErrorMode`(설정 화면이 다루는 사용자 선택)와 이 타입(판에 동결된 도메인 값)을
// 분리한다 — 설정은 "다음 판부터 적용될 기본값"이고 이 값은 "이미 시작된 판의 불변 정책"이다.

nonisolated enum GameErrorMode: String, Equatable, Sendable {
    case immediate
    case manual

    /// 현재 `AppSettings.ErrorMode` 선택으로부터 판 시작 시점의 동결 값을 만든다.
    nonisolated static func from(_ settingsMode: AppSettings.ErrorMode) -> GameErrorMode {
        switch settingsMode {
        case .immediate: return .immediate
        case .manual: return .manual
        }
    }
}
