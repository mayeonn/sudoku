# 아키텍처

현재 1.0.2 소스의 주요 책임과 실행·데이터 경계를 설명한다. 개발 중 검토한 대안과 실패 사례는 해당 기능의 PR 및 커밋에서 확인할 수 있다.

## 계층과 구성

| 영역 | 책임 |
| --- | --- |
| [App](../sudoku/App) | composition root, 앱 수명주기, 탭·게임 flow, 사용자 저장소 초기화 |
| [Core/Engine](../sudoku/Core/Engine) | 보드·후보, 퍼즐 생성·검증·논리 풀이, 변환·canonical identity |
| [Core/UseCases](../sudoku/Core/UseCases) | 퍼즐 공급·보충, 게임 완료 기록, 통계 조회 |
| [Core/Repositories](../sudoku/Core/Repositories) · [Persistence](../sudoku/Core/Persistence) | SwiftData 및 저장 경계, schema/fixture 계약 |
| [Features](../sudoku/Features) | 화면별 ViewModel, 게임 상태, 입력·렌더링·표시 |
| [Core/DesignSystem](../sudoku/Core/DesignSystem) | 공통 컴포넌트, 색상, 타이포그래피 |
| [Core/Scoring](../sudoku/Core/Scoring) | 점수 순수 함수와 성취 판정 |

Feature는 SwiftData container를 직접 소유하지 않는다. 필요한 저장 port와 유스케이스를 통해 읽고 쓰며 [LocalGameStores](../sudoku/App/LocalGameStores.swift)와 [AppRootView](../sudoku/App/AppRootView.swift)에서 구성한다.

## 퍼즐 엔진과 공급

    번들 골격 / 백그라운드 생성
        → 유일해·난이도·논리 완결·canonical ID 검증
        → PuzzleBankRepository (claim / 보충)
        → ServePuzzleUseCase (동형 변환 / 새 시도 identity)
        → 준비된 GameState
        → GameViewModel / 게임 화면

난이도별 활성 골격 10개, 골격당 최대 5회 공급, 최근 7개 제외 정책을 사용한다. 이미 검증한 퍼즐을 공급하므로 게임 진입 때 Solver를 재실행하거나 foreground에서 퍼즐을 새로 생성하지 않는다. 공급 후보가 없으면 일시 사용 불가를 표현한다. 앱 루트의 Coordinator가 보충 worker 수명을 소유하며 공급 전 취소 및 종료를 기다린다.

| identity | 의미 |
| --- | --- |
| attemptID | 개별 플레이 시도 (진행·완료 기록 키) |
| puzzleID | 실제 공급한 변형 보드의 안정 hash |
| skeletonID | canonical 골격의 안정 hash (중복 및 사용 추적) |

[PuzzleGenerator](../sudoku/Core/Engine/PuzzleGenerator.swift) · [Solver](../sudoku/Core/Engine/Solver.swift) · [SudokuTransformation](../sudoku/Core/Engine/SudokuTransformation.swift) · [ServePuzzleUseCase](../sudoku/Core/UseCases/ServePuzzleUseCase.swift) · [PuzzleBankCoordinator](../sudoku/Core/UseCases/PuzzleBankCoordinator.swift).

## 힌트 및 게임 상태

[GameState](../sudoku/Features/Game/GameState.swift)는 실제 보드 값, 후보 메모, 적용한 논리 제거와 근거, 게임 규칙 및 칸별 점수를 소유한다. Solver의 SolveStep은 성립 house와 제거 house, 패턴/배치/제거를 표현한다. [HintEngine](../sudoku/Core/Engine/HintEngine.swift)은 현재 보드에서 가능한 근거를 구성하며 표시 계층은 힌트 페이지와 강조를 맡는다. 메모·논리 제거는 별개이고, 힌트 사용량은 편집 Undo에 포함되지 않는다.

GameViewModel은 상태 전이 및 편집을 관리한다. [GamePresentationState](../sudoku/Features/Game/GamePresentationState.swift)는 보드·조작부에 필요한 projection을 정의하고 입력이 같으면 동기화 계산을 건너뛴다. [SudokuGridView](../sudoku/Features/Game/SudokuGridView.swift)의 셀은 표시 값으로 그린다. 화면의 타이머 작업은 수명주기에 맞춰 관리한다.

## 점수와 기록

ScoreCalculator는 계산만 담당한다. 정답 non-given 칸의 확정 시간에 봉인한 점수를 GameState.cellScores에 저장하고 값과 점수를 함께 Undo/erase한다. 누적 오답은 편집 Undo와 독립이다.

    cellScore(t) = clamp(C0 - 4*t, 640, C0)
    score = max(0, sum(cellScores) - mistakeCount * round(C0 * 0.08))
    C0 = Easy 1000 / Normal 1300 / Hard 1700

판 전체의 별도 누적 점수 상태나 기법별 보너스를 두지 않는다. 즉시 표시와 완료 기록은 동일한 원장에서 파생하며 점수는 풀이 순서에 의존한다. 완료 기록은 attemptID 기준 멱등 저장되고 통계는 저장된 기록에서 파생한다.

[ScoreCalculator](../sudoku/Core/Scoring/ScoreCalculator.swift) · [BoardEdit](../sudoku/Features/Game/BoardEdit.swift) · [FinalizeTerminalGameUseCase](../sudoku/Core/UseCases/FinalizeTerminalGameUseCase.swift).

## 영속 저장과 복구

| 데이터 | 저장 및 복구 |
| --- | --- |
| 사용자 진행·완료 기록 | UserDataContainer, open 실패 시 안내·재시도, 비파괴 보존 |
| 골격 및 퍼즐 공급 메타데이터 | PuzzleBankContainer, 검증한 골격으로 재구성 가능, 백업 제외 |
| 설정 | 로컬 포맷, 판 규칙은 시작 시 GameState에 고정 |

완료는 terminal snapshot → 완료 기록 확정 → 진행 제거 순서로 처리한다. 실패하면 checkpoint에서 재시도한다. 새 게임은 준비 및 저장 성공 후 기존 진행을 교체한다.

- 공개 v1 기준선: 진행 snapshot v7, 설정 snapshot v2. 이후 적용한 논리 제거와 provenance를 v8에 저장하고 v7에서 없던 이력은 빈 상태로 이전한다.
- 지원하지 않는 사용자 데이터 형식은 암묵적으로 삭제하거나 덮어쓰지 않는다. 공개 fixture의 기대값 변경은 호환성 결정과 회귀 검증을 수반한다.

[AppModelContainers](../sudoku/Core/Persistence/AppModelContainers.swift) · [UserDataSchema](../sudoku/Core/Persistence/UserDataSchema.swift) · [UserDataStoreLoader](../sudoku/App/UserDataStoreLoader.swift) · [GameStateSnapshot](../sudoku/Features/Game/GameStateSnapshot.swift) · [공개 v1 fixture](../sudokuTests/Fixtures/PublicV1).

## 화면과 기기

홈·기록·설정은 탭으로 제공하며 게임은 독립된 flow로 연다. 넓은 기기에서 읽기 폭과 플레이 폭을 구분한다. 보드 옆 조작부에 충분한 폭이 있는지 판단해 좌우 혹은 세로 배치를 정하고, 화면 폭에 따라 GameTypography 및 힌트 표면(popover/시트)을 선택한다.

[GameFlowView](../sudoku/App/GameFlowView.swift) · [GameView](../sudoku/Features/Game/GameView.swift) · [GameTypography](../sudoku/Features/Game/GameTypography.swift).

## 검증 경계

- [Engine 테스트](../sudokuTests/Engine): 유일해, 풀이 단계·취소, 변환 및 결정성.
- [Core 테스트](../sudokuTests/Core): 공급 정책·취소 경합, 점수, 저장 실패 경계.
- [Game 테스트](../sudokuTests/Game): 입력/Undo, 힌트, 표시 상태 및 복구.
- [Migration 테스트](../sudokuTests/Migration): 출시 baseline과 비파괴 호환성.
- [UI 테스트](../sudokuUITests): 매 실행 빈 in-memory 사용자 store를 사용하며 생산 저장소와 분리한다.
- [계층 검사](../scripts/check_architecture.py) 및 [String Catalog 검사](../scripts/gen_localizable.py). [테스트 진입점](../scripts/test.sh)의 Xcode build/unit/ui 검사는 macOS에서 실행한다.
