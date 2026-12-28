// GameView.swift
// sudoku
//
// 게임 플레이 화면의 조립·입력 해석·UI 상태 보유 지점.
//
// 설계 경계:
// - 레이아웃 조립과 입력 해석(탭/드래그 index → 선택/입력), 선택/강조/고정 모드 상태 보유를 담당한다.
// - 3단계 한정으로 @State mock 데이터를 보유한다. 4단계에서 GameViewModel(@Observable)로 교체 시에도
//   하위 컴포넌트의 콜백 시그니처(탭 index, 드래그 index, undo/erase/pencil/hint)는 그대로 유지된다.
// - CellRenderState 우선순위 결정과 FixedNumberMode 전이를 이 View가 소유·호출한다.
//   하위 컴포넌트는 순수 렌더/표시만 담당한다.
//
// 레이아웃 예산(회귀 방지):
// - 최상위 VStack(spacing: 0)에서 Header/Toolbar/NumberPad/Ad를 고정·최소 영역으로 배치하고,
//   Grid만 남은 영역 안에서 정사각형으로 그린다. Grid 컨테이너에 .infinity 프레임을 주지 않는다.
// - 가로 환경에서는 별도 View 계층 없이 GameView 내부에서만 HStack 재배치로 분기한다.

import SwiftUI

// MARK: - GameView

struct GameView: View {

    // MARK: 3단계 한정 mock 상태 (4단계에서 GameViewModel로 교체)

    /// 각 셀의 확정 숫자(nil = 빈 칸). count == 81, row-major.
    @State private var values: [Int?] = GameView.sampleValues()

    /// 각 셀의 고정(given) 여부. count == 81, row-major.
    @State private var isGiven: [Bool] = GameView.sampleGiven()

    /// 각 셀의 연필 마크. count == 81, row-major.
    @State private var pencilMarks: [Set<Int>] = Array(repeating: [], count: 81)

    /// 현재 선택된 셀 index 집합(드래그 다중 선택 지원).
    @State private var selectedIndices: Set<Int> = []

    /// 현재 강조 중인 숫자(같은 숫자 강조). nil이면 없음.
    @State private var highlightedNumber: Int?

    /// 고정 입력 모드 상태(순수 전이 함수로 갱신).
    @State private var fixedMode: FixedNumberMode = .inactive

    /// 확정 입력 / 연필 입력 모드.
    @State private var inputMode: InputMode = .normal

    /// 힌트 대상 셀 index 집합(3단계에서는 비어 있음, 5단계 연동 예정).
    @State private var hintTargetIndices: Set<Int> = []

    /// 진행 중인 드래그에서 아직 첫 진입 셀을 받지 않았는지 여부.
    /// onDragBegin에서 true로 세워지고, 첫 handleDragSelect에서 소비된다.
    /// 이로써 "새 드래그의 첫 셀"은 선택을 교체하고 이후 셀만 누적한다.
    @State private var isNewDrag = false

    var body: some View {
        GeometryReader { proxy in
            let isLandscape = proxy.size.width > proxy.size.height
            Group {
                if isLandscape {
                    landscapeLayout
                } else {
                    portraitLayout
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    // MARK: - 레이아웃 (세로)

    private var portraitLayout: some View {
        VStack(spacing: 0) {
            headerSection

            // Grid만 남은 영역 안에서 정사각형으로 배치. .infinity 프레임 금지.
            gridSection
                .layoutPriority(1)

            controlsSection

            AdBannerPlaceholderView()
        }
    }

    // MARK: - 레이아웃 (가로)

    private var landscapeLayout: some View {
        VStack(spacing: 0) {
            headerSection

            HStack(spacing: 12) {
                // 왼쪽: 정사각형 Grid.
                gridSection
                    .layoutPriority(1)

                // 오른쪽: 툴바 + 숫자 패드 세로 스택.
                VStack(spacing: 12) {
                    Spacer(minLength: 0)
                    controlsSection
                    Spacer(minLength: 0)
                }
                .frame(maxWidth: 320)
            }

            AdBannerPlaceholderView()
        }
    }

    // MARK: - 공통 섹션

    /// 점수/실수/시간 헤더. 3단계에서는 표시 확인용 고정값을 넘긴다.
    private var headerSection: some View {
        GameHeaderView(
            score: 0,
            mistakeCount: 0,
            mistakeLimit: GameView.sampleMistakeLimit,
            elapsedTimeText: "00:00"
        )
    }

    /// 정사각형 그리드 섹션. 부모가 준 영역 안에서만 크기를 잡는다.
    private var gridSection: some View {
        SudokuGridView(
            values: values,
            isGiven: isGiven,
            renderStates: renderStates,
            pencilMarks: pencilMarks,
            onTap: handleTap(index:),
            onDragBegin: handleDragBegin,
            onDragSelect: handleDragSelect(index:)
        )
        .padding(8)
    }

    /// 툴바 + 숫자 패드.
    private var controlsSection: some View {
        VStack(spacing: 12) {
            GameToolbarView(
                isPencilMode: inputMode.isPencil,
                canUndo: false,
                // 3단계에서는 힌트 정책이 없으므로 사용 가능 상태만 확인할 수 있게 고정값을 준다.
                hintCount: GameView.sampleHintCount,
                onUndo: handleUndo,
                onErase: handleErase,
                onTogglePencil: handleTogglePencil,
                onHint: handleHint
            )

            NumberPadView(
                remainingCounts: remainingCounts,
                pinnedNumber: fixedMode.fixedNumber,
                onTap: handleNumberTap(number:),
                onLongPress: handleNumberLongPress(number:)
            )
        }
        .padding(.vertical, 8)
    }

    // MARK: - 파생 렌더 상태 (우선순위는 이 View가 소유)

    /// SudokuGridView에 넘길 최종 렌더 상태 배열.
    private var renderStates: [CellRenderState] {
        CellRenderState.resolveBoard(
            selectedIndices: selectedIndices,
            relatedIndices: relatedIndices,
            sameNumberIndices: sameNumberIndices,
            hintTargetIndices: hintTargetIndices,
            errorIndices: []  // 3단계에서는 오답 판정을 하지 않음(4단계 책임).
        )
    }

    /// 선택된 셀들과 같은 행/열/박스에 속하는 index 집합.
    private var relatedIndices: Set<Int> {
        var result: Set<Int> = []
        for index in selectedIndices {
            let (row, column) = (index / 9, index % 9)
            for peer in Board.peers(row: row, column: column) {
                result.insert(peer)
            }
        }
        return result
    }

    /// 현재 강조 숫자와 같은 값을 가진 셀 index 집합.
    private var sameNumberIndices: Set<Int> {
        guard let number = highlightedNumber else { return [] }
        var result: Set<Int> = []
        for index in 0..<81 where values[index] == number {
            result.insert(index)
        }
        return result
    }

    /// 각 숫자(1~9)의 남은 입력 가능 개수(9 - 현재 보드에 놓인 개수).
    private var remainingCounts: [Int: Int] {
        var placed = [Int: Int]()
        for value in values {
            if let value { placed[value, default: 0] += 1 }
        }
        var result = [Int: Int]()
        for number in 1...9 {
            result[number] = max(9 - (placed[number] ?? 0), 0)
        }
        return result
    }

    // MARK: - 입력 해석 (그리드)

    /// 셀 탭 처리. 고정 모드면 고정 숫자를 입력하고, 아니면 선택만 바꾼다.
    /// 탭은 순수 함수(updatedSelection, .tap)로 항상 단일 선택으로 교체한다.
    private func handleTap(index: Int) {
        selectedIndices = GameInputGeometry.updatedSelection(
            current: selectedIndices,
            action: .tap,
            index: index
        )
        if let fixed = fixedMode.fixedNumber {
            // 고정 모드 중 칸 탭 → 고정 숫자 입력.
            input(number: fixed, at: [index])
        } else {
            // 의도된 동작: 빈 칸 탭 시 highlightedNumber가 nil이 되어 sameNumber 강조가 해제된다.
            // "같은 숫자 강조"는 마지막에 선택한 셀의 값 기준으로 정의한다(패드 입력이 아니라 셀 선택 기준).
            // 4단계 GameViewModel 이관 시에도 이 정책(선택 셀 값 기준)을 유지한다.
            highlightedNumber = values[index]
        }
    }

    /// 새 드래그 제스처가 시작될 때 호출된다.
    /// 다음 handleDragSelect(첫 진입 셀)에서 이전 선택을 교체하도록 플래그만 세운다.
    /// (Grid는 정책을 모르고 생명주기 신호만 올리며, 교체 여부 판단은 GameView가 한다.)
    private func handleDragBegin() {
        isNewDrag = true
    }

    /// 드래그로 진입한 셀 처리. 순수 함수(updatedSelection)로 선택 집합을 갱신한다.
    /// - 새 드래그의 첫 셀(isNewDrag)은 이전 선택을 버리고 그 셀로 새로 시작한다.
    /// - 이후 진입 셀은 기존 선택에 누적한다(자유 다중 선택).
    /// 고정 모드면 진입한 셀에 즉시 고정 숫자를 입력한다.
    private func handleDragSelect(index: Int) {
        let action: GameInputGeometry.SelectionAction = isNewDrag ? .dragBegin : .dragMove
        isNewDrag = false
        selectedIndices = GameInputGeometry.updatedSelection(
            current: selectedIndices,
            action: action,
            index: index
        )
        if let fixed = fixedMode.fixedNumber {
            input(number: fixed, at: [index])
        } else {
            highlightedNumber = nil
        }
    }

    // MARK: - 입력 해석 (숫자 패드)

    /// 숫자 탭: 고정 모드 전이를 적용하고, 선택된 셀에 숫자를 입력한다.
    private func handleNumberTap(number: Int) {
        // 고정 모드 전이(순수 함수)를 GameView가 소유·호출.
        fixedMode = fixedMode.afterTap(number: number)
        highlightedNumber = number
        if !selectedIndices.isEmpty {
            input(number: number, at: selectedIndices)
        }
    }

    /// 숫자 Long Press: 고정 모드 전이만 적용(진입/유지/전환).
    private func handleNumberLongPress(number: Int) {
        fixedMode = fixedMode.afterLongPress(number: number)
        highlightedNumber = number
    }

    // MARK: - 실제 입력 반영 (3단계 mock)

    /// 대상 셀들에 숫자를 반영한다. 연필 모드면 후보 토글, 아니면 확정 숫자 입력.
    /// (고정 given 셀은 변경하지 않는다.)
    private func input(number: Int, at indices: Set<Int>) {
        for index in indices where !isGiven[index] {
            if inputMode.isPencil {
                if pencilMarks[index].contains(number) {
                    pencilMarks[index].remove(number)
                } else {
                    pencilMarks[index].insert(number)
                }
            } else {
                values[index] = number
                pencilMarks[index] = []
            }
        }
    }

    // MARK: - 툴바 동작

    private func handleUndo() {
        // 3단계에서는 undo 스택을 보유하지 않는다(4단계 책임).
    }

    private func handleErase() {
        for index in selectedIndices where !isGiven[index] {
            values[index] = nil
            pencilMarks[index] = []
        }
    }

    private func handleTogglePencil() {
        inputMode = inputMode.toggled()
    }

    private func handleHint() {
        // 힌트 로직은 5단계 책임. 3단계에서는 no-op.
    }

    // MARK: - 3단계 샘플 데이터

    /// 실수 허용 한도 표시 확인용 값. 실제 정책은 4단계 책임.
    private static let sampleMistakeLimit: Int? = 3

    /// 힌트 버튼 활성 상태 확인용 값. 실제 지급/소모 정책은 5단계 책임.
    private static let sampleHintCount = 3

    /// 데모용 샘플 보드 값.
    private static func sampleValues() -> [Int?] {
        var values = [Int?](repeating: nil, count: 81)
        let givens: [(Int, Int)] = [
            (0, 5), (1, 3), (4, 7),
            (9, 6), (12, 1), (13, 9), (14, 5),
            (19, 9), (20, 8), (25, 6),
        ]
        for (index, value) in givens {
            values[index] = value
        }
        return values
    }

    /// 샘플 given 마스크(sampleValues와 동일 인덱스).
    private static func sampleGiven() -> [Bool] {
        var given = [Bool](repeating: false, count: 81)
        for index in [0, 1, 4, 9, 12, 13, 14, 19, 20, 25] {
            given[index] = true
        }
        return given
    }
}

// MARK: - Preview

#Preview {
    GameView()
}
