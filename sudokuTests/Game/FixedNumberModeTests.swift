// FixedNumberModeTests.swift
// sudokuTests
//
// FixedNumberMode 순수 전이 함수 테스트.
// REQUIREMENTS 02의 5개 전이를 모두 검증한다.

import Testing

@testable import sudoku

struct FixedNumberModeTests {

    // MARK: - 5개 전이

    /// 1) 숫자 Long Press → 해당 숫자 고정 모드 진입.
    @Test func longPressFromInactiveEntersMode() {
        let mode = FixedNumberMode.inactive.afterLongPress(number: 5)
        #expect(mode == .active(number: 5))
        #expect(mode.fixedNumber == 5)
        #expect(mode.isActive)
    }

    /// 2) 같은 숫자 Long Press → 고정 모드 유지.
    @Test func longPressSameNumberKeepsMode() {
        let mode = FixedNumberMode.active(number: 5).afterLongPress(number: 5)
        #expect(mode == .active(number: 5))
    }

    /// 3) 같은 숫자 탭 → 고정 모드 해제.
    @Test func tapSameNumberExitsMode() {
        let mode = FixedNumberMode.active(number: 5).afterTap(number: 5)
        #expect(mode == .inactive)
        #expect(mode.fixedNumber == nil)
        #expect(!mode.isActive)
    }

    /// 4) 다른 숫자 탭 → 고정 모드 해제(+ 그 숫자로 전환은 해제 상태로 수렴).
    @Test func tapDifferentNumberExitsMode() {
        let mode = FixedNumberMode.active(number: 5).afterTap(number: 3)
        #expect(mode == .inactive)
    }

    /// 5) 다른 숫자 Long Press → 고정 모드 유지 + 그 숫자로 전환.
    @Test func longPressDifferentNumberSwitchesAndKeeps() {
        let mode = FixedNumberMode.active(number: 5).afterLongPress(number: 3)
        #expect(mode == .active(number: 3))
        #expect(mode.fixedNumber == 3)
    }

    // MARK: - 비활성에서 탭

    @Test func tapFromInactiveStaysInactive() {
        let mode = FixedNumberMode.inactive.afterTap(number: 7)
        #expect(mode == .inactive)
    }

    // MARK: - 접근자

    @Test func inactiveHasNoFixedNumber() {
        #expect(FixedNumberMode.inactive.fixedNumber == nil)
        #expect(!FixedNumberMode.inactive.isActive)
    }
}
