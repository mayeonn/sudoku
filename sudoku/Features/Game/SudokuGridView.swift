// SudokuGridView.swift
// sudoku
//
// 9×9 스도쿠 그리드를 그리는 순수 렌더 컴포넌트.
//
// 설계 경계(UI-only):
// - 입력 모드/고정 숫자/연필 모드/게임 규칙을 알지 않는다.
// - 렌더에 필요한 값(숫자, 고정 여부, 렌더 상태, 연필 마크)만 값으로 주입받는다.
// - 탭/드래그로 얻은 flat index(0..<81, row-major)만 콜백으로 상위에 전달한다.
//   선택/입력 해석은 전적으로 상위(GameView)의 책임이다.
// - LongPressGesture는 이 그리드에 절대 추가하지 않는다(고정 모드는 NumberPad 전용).

import SwiftUI
import os

// MARK: - SudokuGridView

struct SudokuGridView: View {

    /// 손가락이 머무는 동안에만 존재하는 UI 피드백이다. 선택/입력 도메인 상태와 분리해
    /// touch-down에서 즉시 표시하되, 실제 콜백은 기존처럼 release 또는 drag에서만 확정한다.
    private struct TouchFeedbackState {
        var pressedIndex: Int?
        var didBecomeDrag = false
    }

    // MARK: 렌더 입력(값 주입)

    /// 각 셀의 확정 숫자. nil이면 빈 칸. count == 81, row-major.
    let values: [Int?]

    /// 각 셀이 고정(given) 숫자인지 여부. count == 81, row-major.
    let isGiven: [Bool]

    /// 강조 숫자와 그 숫자를 포함한 연필 메모 칸. 배경 상태와 분리해 글자만 강조한다.
    var pencilMarkHighlight: PencilMarkHighlight?

    /// 각 셀의 렌더 상태. count == 81, row-major.
    /// 우선순위는 상위(GameView)가 이미 결정해 최종 상태만 전달한다.
    let renderStates: [CellRenderState]

    /// 각 셀의 연필(메모) 후보 숫자 집합. count == 81, row-major.
    /// 확정 숫자가 있는 셀에서는 표시하지 않는다.
    let pencilMarks: [Set<Int>]

    /// 활성 후보 제거 힌트의 칸별 미리보기(5-2). 비어 있지 않은 칸은 **영속 메모 대신**
    /// 이 미리보기를 그린다 — 유효 후보를 옅게, 제거 대상을 지워질 것으로 강조한다.
    /// 메모가 없는 칸에서도 "무엇이 어디서 지워지는지"를 보여주기 위한 세션 표시 상태다.
    var hintCandidatePreview: [Int: HintCandidatePreview] = [:]

    var rejectedIndices: Set<Int> = []
    var rejectionTick: Int = 0

    // MARK: 콜백(index-only)

    /// 셀 탭 시 해당 셀의 flat index를 전달한다.
    var onTap: (Int) -> Void = { _ in }

    /// 새 드래그 제스처가 시작(첫 드래그 판정)될 때 한 번 호출된다.
    /// 이 콜백은 제스처 "생명주기" 신호일 뿐이며 선택/입력 정책을 담지 않는다.
    /// 이전 드래그/탭 선택을 새 드래그로 교체할지 여부는 전적으로 상위(GameView)가 결정한다.
    /// (이 신호가 없으면 상위는 "새 드래그 시작"을 알 수 없어 선택이 잘못 누적된다.)
    var onDragBegin: () -> Void = {}

    /// 드래그 중 새 셀에 "진입"할 때마다 그 셀의 flat index를 순차 전달한다.
    /// 선택 집합 누적은 상위(GameView)의 책임이다.
    var onDragSelect: (Int) -> Void = { _ in }

    // MARK: 내부 제스처 상태

    /// 현재 제스처가 진행 중인지 여부. 첫 onChanged를 감지해 상태를 초기화하는 데 쓴다.
    /// (분류에 필요한 시작점은 gesture.startLocation을 직접 사용하므로 따로 보관하지 않는다.)
    @State private var isGestureActive = false

    /// 드래그 중 마지막으로 콜백한 셀 index. 같은 셀 반복 콜백을 막는다.
    @State private var lastDraggedIndex: Int?

    /// 이번 제스처가 드래그로 판정되었는지. true면 종료 시 탭 콜백을 보내지 않는다.
    @State private var didDrag = false

    /// `@GestureState`를 써서 제스처 취소·화면 전환에도 pressed 표시가 자동으로 사라지게 한다.
    /// `didBecomeDrag`는 한 번 drag가 된 손가락이 시작점 근처로 돌아와도 tap 피드백을 되살리지 않는다.
    @GestureState private var touchFeedback = TouchFeedbackState()

    var body: some View {
        // 부모가 배정한 정사각형 영역 안에서만 그린다.
        // (전체 화면 점유를 막기 위해 프레임 상한은 상위 레이아웃이 책임진다.)
        GeometryReader { proxy in
            let gridSize = min(proxy.size.width, proxy.size.height)
            let cellSize = gridSize / CGFloat(GameInputGeometry.cellCount)

            ZStack(alignment: .topLeading) {
                cells(cellSize: cellSize)
                gridLines(gridSize: gridSize, cellSize: cellSize)
            }
            .frame(width: gridSize, height: gridSize)
            .contentShape(Rectangle())
            .gesture(dragGesture(gridSize: gridSize))
            // UI 테스트에서 그리드와 각 칸을 찾기 위한 식별자 컨테이너.
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("grid")
        }
        // 정사각형 유지: 부모가 준 영역 안에서 1:1 비율을 지킨다.
        .aspectRatio(1, contentMode: .fit)
    }

    // MARK: - 셀 렌더

    /// 81개 셀의 숫자/배경을 그린다.
    private func cells(cellSize: CGFloat) -> some View {
        ForEach(0..<81, id: \.self) { index in
            let (row, column) = (index / 9, index % 9)
            cellView(index: index, cellSize: cellSize)
                .frame(width: cellSize, height: cellSize)
                .modifier(
                    RejectedCellShake(
                        tick: rejectionTick,
                        isRejected: rejectedIndices.contains(index)
                    )
                )
                .offset(
                    x: CGFloat(column) * cellSize,
                    y: CGFloat(row) * cellSize
                )
        }
    }

    /// 한 셀의 배경색, 숫자 또는 연필 마크를 그린다.
    private func cellView(index: Int, cellSize: CGFloat) -> some View {
        let state = renderStates[index]
        return ZStack {
            Rectangle()
                .fill(backgroundColor(for: state))
            // 힌트 대상은 채움만으로 구분하지 않고 테두리까지 사용한다.
            if state == .hintTarget {
                Rectangle()
                    .strokeBorder(AppPalette.hintBorder, lineWidth: max(1.5, cellSize * 0.06))
            }
            if touchFeedback.pressedIndex == index {
                Rectangle()
                    .fill(AppPalette.sameNumberFill)
            }
            cellContent(index: index, cellSize: cellSize)
        }
        // UI 테스트용 칸 식별자. index는 0~80이며 행 = index / 9, 열 = index % 9.
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("cell_\(index)")
    }

    /// 확정 숫자가 있으면 숫자를, 없으면 연필 마크를 그린다.
    @ViewBuilder
    private func cellContent(index: Int, cellSize: CGFloat) -> some View {
        if let value = values[index] {
            Text(verbatim: String(value))
                // Dynamic Type에 맞춰 셀 크기에 비례하는 상대 폰트 사용.
                .font(.system(size: cellSize * 0.6, weight: .regular))
                .foregroundStyle(numberColor(index: index))
                .minimumScaleFactor(0.5)
        } else if let preview = hintCandidatePreview[index], !preview.candidates.isEmpty {
            // 후보 제거 힌트 미리보기: 영속 메모 대신 유효 후보를 그리고 제거 대상을 강조한다(5-2).
            hintPreviewGrid(preview, cellSize: cellSize)
        } else if !pencilMarks[index].isEmpty {
            pencilMarkGrid(
                pencilMarks[index],
                highlightedNumber: pencilMarkHighlight?.cellIndices.contains(index) == true
                    ? pencilMarkHighlight?.number
                    : nil,
                cellSize: cellSize
            )
        }
    }

    /// 후보 제거 미리보기를 3×3 미니 그리드로 그린다(5-2).
    /// 유효 후보는 옅게, 제거 대상은 빨간 굵은 글씨 + 취소선으로 "지워질 것"임을 보여준다.
    private func hintPreviewGrid(
        _ preview: HintCandidatePreview,
        cellSize: CGFloat
    ) -> some View {
        let markFont = cellSize * 0.22
        return VStack(spacing: 0) {
            ForEach(0..<3, id: \.self) { r in
                HStack(spacing: 0) {
                    ForEach(0..<3, id: \.self) { c in
                        let number = r * 3 + c + 1
                        let isCandidate = preview.candidates.contains(number)
                        let isRemoved = preview.removed.contains(number)
                        Text(verbatim: isCandidate ? String(number) : " ")
                            .font(.system(size: markFont, weight: isRemoved ? .bold : .regular))
                            .foregroundStyle(isRemoved ? AppPalette.errorText : Color.secondary)
                            .strikethrough(isRemoved, color: AppPalette.errorText)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                }
            }
        }
        .padding(cellSize * 0.05)
    }

    /// 연필 마크를 3×3 미니 그리드로 배치한다.
    private func pencilMarkGrid(
        _ marks: Set<Int>,
        highlightedNumber: Int?,
        cellSize: CGFloat
    ) -> some View {
        let markFont = cellSize * 0.22
        return VStack(spacing: 0) {
            ForEach(0..<3, id: \.self) { r in
                HStack(spacing: 0) {
                    ForEach(0..<3, id: \.self) { c in
                        let number = r * 3 + c + 1
                        let isMatch = number == highlightedNumber
                        Text(verbatim: marks.contains(number) ? String(number) : " ")
                            .font(.system(size: markFont, weight: isMatch ? .bold : .regular))
                            .foregroundStyle(isMatch ? AppPalette.pencilMarkHighlight : Color.secondary)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                }
            }
        }
        .padding(cellSize * 0.05)
    }

    // MARK: - 그리드 선(3×3 박스 경계)

    /// 얇은 셀 경계선과 굵은 3×3 박스 경계선을 그린다.
    private func gridLines(gridSize: CGFloat, cellSize: CGFloat) -> some View {
        Path { path in
            for i in 0...GameInputGeometry.cellCount {
                let position = CGFloat(i) * cellSize
                // 세로선
                path.move(to: CGPoint(x: position, y: 0))
                path.addLine(to: CGPoint(x: position, y: gridSize))
                // 가로선
                path.move(to: CGPoint(x: 0, y: position))
                path.addLine(to: CGPoint(x: gridSize, y: position))
            }
        }
        .stroke(AppPalette.gridLine, lineWidth: 0.5)
        .overlay(boxLines(gridSize: gridSize, cellSize: cellSize))
    }

    /// 3×3 박스 경계를 굵게 덧그린다.
    private func boxLines(gridSize: CGFloat, cellSize: CGFloat) -> some View {
        Path { path in
            for i in stride(from: 0, through: GameInputGeometry.cellCount, by: 3) {
                let position = CGFloat(i) * cellSize
                path.move(to: CGPoint(x: position, y: 0))
                path.addLine(to: CGPoint(x: position, y: gridSize))
                path.move(to: CGPoint(x: 0, y: position))
                path.addLine(to: CGPoint(x: gridSize, y: position))
            }
        }
        .stroke(AppPalette.gridBoxLine, lineWidth: 1.5)
    }

    // MARK: - 제스처

    /// 단일 DragGesture(minimumDistance: 0)로 탭과 드래그를 통합 처리한다.
    /// 이동 거리 임계값으로 GameInputGeometry가 종류를 판정하므로
    /// 별도의 TapGesture와 충돌하지 않는다.
    private func dragGesture(gridSize: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .updating($touchFeedback) { gesture, feedback, _ in
                guard !feedback.didBecomeDrag else { return }
                let kind = GameInputGeometry.classifyGesture(
                    start: gesture.startLocation,
                    current: gesture.location
                )
                if kind == .drag {
                    feedback.didBecomeDrag = true
                    feedback.pressedIndex = nil
                } else if feedback.pressedIndex == nil {
                    feedback.pressedIndex = GameInputGeometry.index(
                        at: gesture.startLocation,
                        gridSize: gridSize
                    )
                }
            }
            .onChanged { gesture in
                if !isGestureActive {
                    isGestureActive = true
                    lastDraggedIndex = nil
                    didDrag = false
                    if let index = GameInputGeometry.index(
                        at: gesture.startLocation,
                        gridSize: gridSize
                    ) {
                        SudokuPerformanceSignposts.inputSignposter.emitEvent(
                            "CellTouchDown",
                            "index=\(index)"
                        )
                    }
                }

                let kind = GameInputGeometry.classifyGesture(
                    start: gesture.startLocation,
                    current: gesture.location
                )

                guard kind == .drag else { return }

                // 이 제스처가 처음 드래그로 판정되는 순간 "새 드래그 시작"을 한 번 알린다.
                // (didDrag는 이 제스처가 드래그였음을 종료 시점에 판별하는 데도 쓰인다.)
                if !didDrag {
                    didDrag = true
                    onDragBegin()
                }

                // 드래그 중 새로운 셀에 진입할 때마다 순차 콜백.
                if let index = GameInputGeometry.index(at: gesture.location, gridSize: gridSize),
                    index != lastDraggedIndex
                {
                    lastDraggedIndex = index
                    onDragSelect(index)
                }
            }
            .onEnded { gesture in
                defer {
                    isGestureActive = false
                    lastDraggedIndex = nil
                    didDrag = false
                }

                // 드래그로 판정되었으면 탭 콜백을 보내지 않는다.
                guard !didDrag else { return }

                if let index = GameInputGeometry.index(at: gesture.location, gridSize: gridSize) {
                    onTap(index)
                }
            }
    }

    // MARK: - 스타일 매핑

    /// 렌더 상태를 배경색으로 매핑한다(스타일 매핑만 담당).
    private func backgroundColor(for state: CellRenderState) -> Color {
        switch state {
        case .normal:
            return AppPalette.cardSurface
        case .related:
            return AppPalette.relatedFill
        case .sameNumber:
            return AppPalette.sameNumberFill
        case .hintEvidence:
            return AppPalette.hintEvidenceFill
        case .hintTarget:
            return AppPalette.hintTargetFill
        case .selected:
            return AppPalette.selectionFill
        case .error:
            return AppPalette.errorFill
        }
    }

    /// 숫자 색상: 고정 숫자는 진하게, 오답은 빨강, 사용자 입력은 accent.
    private func numberColor(index: Int) -> Color {
        if renderStates[index] == .error {
            return AppPalette.errorText
        }
        return isGiven[index] ? .primary : AppPalette.accent
    }
}

// Each cell consumes only new events targeting it; mounting a grid never replays an old event.
private struct RejectedCellShake: ViewModifier {
    let tick: Int
    let isRejected: Bool
    @State private var animationTick = 0

    func body(content: Content) -> some View {
        content
            .keyframeAnimator(initialValue: CGFloat.zero, trigger: animationTick) { view, offset in
                view.offset(x: offset)
            } keyframes: { _ in
                LinearKeyframe(4, duration: 0.04)
                LinearKeyframe(-4, duration: 0.06)
                LinearKeyframe(3, duration: 0.06)
                LinearKeyframe(-3, duration: 0.06)
                LinearKeyframe(0, duration: 0.04)
            }
            .onChange(of: tick) { _, _ in
                if isRejected {
                    animationTick += 1
                }
            }
    }
}

// MARK: - Preview

#Preview("스도쿠 그리드") {
    // GameViewModel 없이 값 + no-op 클로저만으로 Preview 가능.
    var values = [Int?](repeating: nil, count: 81)
    values[0] = 5
    values[10] = 3
    values[80] = 9

    var given = [Bool](repeating: false, count: 81)
    given[0] = true

    var states = [CellRenderState](repeating: .normal, count: 81)
    states[10] = .selected
    states[11] = .related
    states[0] = .sameNumber
    states[40] = .hintTarget
    states[80] = .error

    var marks = [Set<Int>](repeating: [], count: 81)
    marks[20] = [1, 3, 7]

    return SudokuGridView(
        values: values,
        isGiven: given,
        pencilMarkHighlight: PencilMarkHighlight(number: 3, cellIndices: [20]),
        renderStates: states,
        pencilMarks: marks
    )
    .padding()
}
