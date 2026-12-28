// SeededRandomNumberGenerator.swift
// sudokuTests
//
// 결정적 테스트를 위한 fixed-seed RNG.
// 동일한 seed로 초기화하면 항상 동일한 난수 시퀀스를 생성한다.
// xoshiro256** 알고리즘 기반의 간단한 구현.
// RNG protocol/서비스 추상화 없이 Swift 표준 RandomNumberGenerator 준수.

import Foundation

/// 고정 시드 난수 생성기. 동일 seed → 동일 시퀀스로 퍼즐 생성 경로를 재현한다.
struct SeededRandomNumberGenerator: RandomNumberGenerator {
    // xoshiro256** state
    private var state: (UInt64, UInt64, UInt64, UInt64)

    /// 단일 UInt64 seed로 초기화. SplitMix64로 초기 state를 파생한다.
    init(seed: UInt64) {
        // SplitMix64로 4개 state 값 생성
        var s = seed
        func next() -> UInt64 {
            s &+= 0x9e3779b97f4a7c15
            var z = s
            z = (z ^ (z >> 30)) &* 0xbf58476d1ce4e5b9
            z = (z ^ (z >> 27)) &* 0x94d049bb133111eb
            return z ^ (z >> 31)
        }
        state = (next(), next(), next(), next())
    }

    mutating func next() -> UInt64 {
        // xoshiro256**
        let result = rotl(state.1 &* 5, 7) &* 9
        let t = state.1 << 17

        state.2 ^= state.0
        state.3 ^= state.1
        state.1 ^= state.2
        state.0 ^= state.3

        state.2 ^= t
        state.3 = rotl(state.3, 45)

        return result
    }

    private func rotl(_ x: UInt64, _ k: Int) -> UInt64 {
        (x << k) | (x >> (64 - k))
    }
}
