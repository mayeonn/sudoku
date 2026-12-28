// CandidateGrid.swift
// sudoku
//
// 스도쿠 솔버의 후보 숫자 관리를 위한 비트마스크 그리드.
// Board로부터 한 번 파생 생성되며, 분석 도중 재생성하지 않는다.
// 각 셀의 후보는 UInt16 비트마스크로 표현: bit i (1-based) → 숫자 i가 후보.
// 예: 0b0000_0000_0010_1010 → 후보 {2, 4, 6}
//
// Board.Cell에는 candidates를 저장하지 않으므로,
// 후보 상태는 SolvingState 내부에서만 유지되어 분석 중 누적된다.

// MARK: - CandidateGrid

/// 81개 UInt16 마스크로 후보 숫자를 관리하는 파생 상태.
/// 값이 이미 채워진 셀은 mask=0 (후보 없음).
/// 빈 셀은 행/열/박스의 기존 값을 제외한 후보 비트를 갖는다.
nonisolated struct CandidateGrid: Sendable, Equatable {
    // MARK: - 상수

    /// 모든 숫자(1~9)가 후보인 full mask: 0b0000_0011_1111_1110 = 0x03FE
    static let fullMask: UInt16 = 0x03FE

    // MARK: - 저장소

    /// 정확히 81개의 UInt16 비트마스크 배열
    private(set) var masks: [UInt16]

    // MARK: - 초기화

    /// Board로부터 초기 후보 그리드를 생성한다.
    /// 이미 값이 있는 셀은 mask=0, 빈 셀은 peer의 기존 값을 제거한 후보 집합.
    /// 이 생성은 분석 시작 시 한 번만 호출되며, 이후 SolvingState.apply(step:)으로만 변경한다.
    nonisolated init(board: Board) {
        // 먼저 모든 셀을 빈 셀(full mask) 또는 채워진 셀(0)으로 초기화
        var grid = [UInt16](repeating: 0, count: 81)
        for i in 0..<81 {
            if board.cells[i].value == nil {
                grid[i] = CandidateGrid.fullMask
            }
            // 값이 있으면 mask=0 유지
        }

        // 각 채워진 셀의 값에 대해 peer 셀의 후보에서 해당 비트를 제거
        for i in 0..<81 {
            guard let value = board.cells[i].value else { continue }
            let bit = CandidateGrid.bit(for: value)
            let (row, col) = Board.position(from: i)
            let peers = Board.peers(row: row, column: col)
            for peerIdx in peers {
                grid[peerIdx] &= ~bit
            }
        }

        self.masks = grid
    }

    /// 빈 그리드(테스트/내부용)
    nonisolated init(masks: [UInt16]) {
        precondition(masks.count == 81, "CandidateGrid는 정확히 81개의 mask가 필요합니다.")
        self.masks = masks
    }

    // MARK: - 비트 연산 유틸리티

    /// 숫자(1~9)에 대응하는 비트 마스크 반환.
    /// bit(for: 1) = 0b10, bit(for: 9) = 0b1000000000
    nonisolated static func bit(for value: Int) -> UInt16 {
        precondition((1...9).contains(value), "유효하지 않은 숫자: \(value)")
        return 1 << value
    }

    /// 주어진 mask에서 후보 숫자 배열을 오름차순으로 추출한다.
    nonisolated static func candidates(from mask: UInt16) -> [Int] {
        var result: [Int] = []
        for v in 1...9 {
            if mask & bit(for: v) != 0 {
                result.append(v)
            }
        }
        return result
    }

    /// 주어진 mask의 후보 개수를 반환한다.
    nonisolated static func count(of mask: UInt16) -> Int {
        // bit 1~9 범위만 유효하므로 popcount에서 bit 0은 항상 0
        Int((mask & fullMask).nonzeroBitCount)
    }

    // MARK: - 접근자

    /// flat index로 후보 마스크에 접근
    subscript(index: Int) -> UInt16 {
        get { masks[index] }
        set { masks[index] = newValue }
    }

    /// (row, column)으로 후보 마스크에 접근
    subscript(row: Int, column: Int) -> UInt16 {
        get { masks[Board.index(row: row, column: column)] }
        set { masks[Board.index(row: row, column: column)] = newValue }
    }

    // MARK: - 변형 연산

    /// 특정 셀의 후보에서 value를 제거한다.
    /// 이미 해당 비트가 없으면 아무 효과 없음.
    mutating func eliminate(value: Int, at index: Int) {
        masks[index] &= ~CandidateGrid.bit(for: value)
    }

    /// 특정 셀의 후보에서 여러 value를 한 번에 제거한다.
    mutating func eliminate(values: [Int], at index: Int) {
        var removeBits: UInt16 = 0
        for v in values {
            removeBits |= CandidateGrid.bit(for: v)
        }
        masks[index] &= ~removeBits
    }

    /// 보드 값에서 파생한 후보에, 이미 적용한 힌트 제거를 추가로 반영한다.
    /// `extraEliminations`가 81칸이 아니면 아무 것도 하지 않는다.
    mutating func applyExtraEliminations(_ extraEliminations: [Set<Int>]) {
        guard extraEliminations.count == 81 else { return }
        for index in 0..<81 {
            let values = extraEliminations[index]
            guard !values.isEmpty else { continue }
            eliminate(values: values.sorted(), at: index)
        }
    }

    /// 특정 셀에 값을 확정한다: mask를 0으로 만들고, peer에서 해당 비트를 제거한다.
    /// Board에 값을 직접 쓰지는 않는다 (SolvingState.apply가 Board+Grid 동시 갱신 책임).
    mutating func placeValue(_ value: Int, at row: Int, column: Int) {
        let idx = Board.index(row: row, column: column)
        masks[idx] = 0
        let bit = CandidateGrid.bit(for: value)
        for peerIdx in Board.peers(row: row, column: column) {
            masks[peerIdx] &= ~bit
        }
    }

    /// 주어진 셀이 후보가 하나뿐인 naked single인지 확인.
    /// 후보가 정확히 1개면 그 값을 반환, 아니면 nil.
    nonisolated func nakedSingle(at index: Int) -> Int? {
        let mask = masks[index]
        guard mask != 0 && (mask & (mask - 1)) == 0 else { return nil }
        // mask가 2의 거듭제곱이면 후보 1개
        return mask.trailingZeroBitCount
    }
}
