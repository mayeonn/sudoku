# 스도쿠 · Sudoku

**[App Store에서 보기 ↗](https://apps.apple.com/kr/app/id6820399422)**　 iPhone · iPad　|　한국어 · English · 日本語

광고 없이 풀 수 있는 숫자 퍼즐입니다. 막히는 순간 힌트를 열면 어떤 칸을 함께 봐야 하는지, 어떤 숫자를 후보에서 제외할 수 있는지 보드 위에서 단계별로 확인할 수 있습니다.

<p align="center">
  <img src="docs/screens/input.webp" width="30%" alt="여러 칸에 숫자와 메모 입력">
  <img src="docs/screens/hint.webp" width="30%" alt="힌트가 행과 열을 강조하고 풀이 순서를 설명하는 화면">
  <img src="docs/screens/logic.webp" width="30%" alt="Swordfish 기법의 근거와 제거 후보를 표시한 보드">
</p>

## 이미 적용한 힌트가 왜 또 나왔을까?

한 칸에 3과 5만 메모해 뒀는데 힌트가 6을 후보에서 지우라고 했습니다. 적용을 눌러도 화면의 메모는 그대로였습니다. 다음 힌트를 요청하자 같은 설명이 돌아왔습니다.

사용자가 일부 숫자만 적어 둔 경우, **메모에 6이 없다는 사실만으로는 6을 논리적으로 제외했는지 알 수 없습니다.** 그래서 1.0.1부터는 힌트로 제외한 후보와 그 근거를 메모와 따로 기록합니다. 다음 풀이 단계는 앞서 적용한 결과를 이어서 사용합니다.

| 같은 칸의 상태 | 적용 전 | 적용 후 |
| --- | --- | --- |
| 사용자가 적은 메모 | 3, 5 | 3, 5 |
| 힌트로 제외한 후보 | 없음 | 6 |

이미 배포된 1.0.0의 저장 파일(v7)에는 이 기록이 없습니다. 파일을 읽을 때 이전에 어떤 수를 제외했는지 추측하면 다음 힌트에 잘못된 근거가 섞일 수 있습니다. 기존 게임은 복원하고, 새 형식(v8)의 후보 제거 이력만 빈 상태로 시작합니다.

[수정 전후 비교](https://github.com/mayeonn/sudoku-swiftui/compare/v1.0.0...v1.0.1) · [부분 메모 재현 테스트](sudokuTests/Game/GameViewModelHintTests.swift) · [저장 형식 변환](sudoku/Features/Game/GameStateSnapshot.swift) · [첫 출시 저장 파일 복원 테스트](sudokuTests/Migration/PublicV1MigrationRegressionTests.swift)

## 설계와 검증

### Hard 난이도 생성 수율을 어떻게 개선했을까?

시도 횟수를 높여도 Hard 생성 수율은 낮았습니다. 최적화 빌드로 병목을 측정하고 난이도 분석·clue 제거 전략·Swordfish 지원을 함께 조정했습니다. 당시 개발 기록에서 Hard 정확 일치율은 10%에서 97%로 개선됐습니다(초기 Hard 30회, 개선 결과 100회 측정, 무작위 표본 편차 있음). 이후에는 논리 풀이가 가능한 판만 뱅크에 입고시켜 생성 수율과 게임 품질을 분리했습니다.

[생성기](sudoku/Core/Engine/PuzzleGenerator.swift) · [퍼즐 검증 테스트](sudokuTests/Engine/PuzzleGeneratorTests.swift)


### 미리 만든 퍼즐이 손상돼도 진행 기록을 지키려면

게임 시작을 기다리는 시간을 줄이기 위해 퍼즐을 미리 만들어 둡니다. 보충 작업은 앱에서 관리하고, 취소가 끝나기 전에 다시 활성화돼도 작업이 중복되지 않게 합니다. 퍼즐은 다시 만들 수 있지만 사용자의 진행 기록은 복원해야 하므로 두 데이터를 별도 저장소로 분리했습니다.

[보충 작업 관리](sudoku/Core/UseCases/PuzzleBankCoordinator.swift) · [취소 후 재시작 테스트](sudokuTests/Core/PuzzleBankCoordinatorTests.swift) · [저장소 손상 복구 테스트](sudokuTests/Core/PersistentStoreSeparationTests.swift)

### 입력 점수와 최종 기록을 어떻게 일치시킬까?

판 전체의 경과 시간으로 점수를 계산하던 구조에서 입력 순간의 칸 점수를 보존하는 모델로 변경했습니다. 값과 점수가 Undo/erase로 함께 변하고 판 점수는 봉인값의 합으로 계산되므로 중복 득점 방어 상태를 따로 두지 않습니다. 기법별 보너스는 실제 퍼즐 데이터에서 필요한 상태를 정의할 근거가 없음을 확인해 철회했습니다.

[점수 검증 테스트](sudokuTests/Core/ScoreCalculatorTests.swift)

### 숫자 하나를 입력할 때 81칸 전체를 다시 계산해야 할까?

타이머가 1초 늘어나도 보드의 숫자는 같습니다. 1.0.2에서는 보드와 조작부가 각자 필요한 값만 관찰하도록 나누고, 각 칸에는 화면에 그릴 값을 전달합니다. 같은 입력을 처리하는 동안 필요한 값이 그대로이면 보드 표시 상태를 다시 계산하지 않습니다.

[표시 상태](sudoku/Features/Game/GamePresentationState.swift) · [상태 동기화](sudoku/Features/Game/GameViewModel.swift) · [셀 렌더링](sudoku/Features/Game/SudokuGridView.swift)

## 실행과 테스트

Xcode에서 `sudoku.xcodeproj`를 열고 `sudoku` 스킴과 iOS 18 이상 시뮬레이터를 선택합니다. 실기기에서 실행하려면 Signing & Capabilities에서 본인의 팀과 사용 가능한 번들 ID를 지정합니다.

```bash
bash scripts/test.sh unit
bash scripts/test.sh ui
```

테스트 스크립트는 Python 3과 Xcode의 명령줄 도구를 사용합니다. UI 테스트는 매 실행 빈 in-memory 사용자 store로 시작합니다.

`python3 scripts/gen_localizable.py --check`와 `python3 scripts/check_architecture.py`에서 문자열 정합성 및 계층 경계도 확인할 수 있습니다.

## 프로젝트 문서

- [제품 요구사항과 게임 규칙](docs/requirements.md)
- [현재 아키텍처와 코드·테스트 경계](docs/architecture.md)
- [기술적 변경과 의사결정 기록(PR)](https://github.com/mayeonn/sudoku-swiftui/pulls?q=is%3Apr+is%3Amerged)

## 버전과 개발 범위

| 버전 | 주요 변경 |
| --- | --- |
| [1.0.0](https://github.com/mayeonn/sudoku-swiftui/tree/v1.0.0) | iPhone 첫 출시. 퍼즐 생성과 논리 풀이, 메모·힌트, 진행 기록 저장 |
| [1.0.1](https://github.com/mayeonn/sudoku-swiftui/tree/v1.0.1) | 부분 메모 힌트 수정과 기존 저장 데이터 이전 |
| [1.0.2](https://github.com/mayeonn/sudoku-swiftui/tree/v1.0.2) | iPad 지원, 결과 화면 개선, 게임 화면 갱신 범위 조정 |

개인 프로젝트로 제품 요구사항·게임 규칙을 정하고, AI 에이전트와 설계 및 구현을 검토하며 최종 적용 결정, 코드 리뷰, 실기기 검수와 출시를 맡았습니다. 구체적인 대안·실패·기여와 검증 범위는 관련 PR 및 커밋에서 확인할 수 있습니다.

본 저장소의 커밋 및 PR 이력은 비공개 원본 저장소의 개발 기록을 바탕으로 공개 준비 시점에 재구성했습니다. 버전 태그는 각 버전의 앱 소스 기준점입니다.
