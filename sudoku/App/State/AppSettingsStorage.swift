// sudoku

import Foundation

struct AppSettingsSnapshot: Codable, Equatable {
    /// 앱의 public v1이 처음 공개한 설정 JSON 포맷. SwiftData schema 버전과는 별개다.
    static let publicV1Version = 2
    static let currentVersion = publicV1Version

    let version: Int
    let themeRaw: String?
    let hapticEnabled: Bool?
    let errorLimitEnabled: Bool?
    let numberHighlightEnabled: Bool?

    init(
        version: Int = Self.currentVersion,
        themeRaw: String?,
        hapticEnabled: Bool?,
        errorLimitEnabled: Bool?,
        numberHighlightEnabled: Bool?
    ) {
        self.version = version
        self.themeRaw = themeRaw
        self.hapticEnabled = hapticEnabled
        self.errorLimitEnabled = errorLimitEnabled
        self.numberHighlightEnabled = numberHighlightEnabled
    }

    private enum CodingKeys: String, CodingKey {
        case version
        case themeRaw
        case hapticEnabled
        case errorLimitEnabled
        case numberHighlightEnabled
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        // 모든 설정 포맷이 영구히 유지하는 계약: 최상위 `version: Int` 키. 없거나 정수가 아니면
        // 손상으로 보고 decode를 실패시킨다. 개별 설정 값은 현재 버전 안에서 독립적으로 기본값을 쓴다.
        version = try container.decode(Int.self, forKey: .version)
        themeRaw = try? container.decode(String.self, forKey: .themeRaw)
        hapticEnabled = try? container.decode(Bool.self, forKey: .hapticEnabled)
        errorLimitEnabled = try? container.decode(Bool.self, forKey: .errorLimitEnabled)
        numberHighlightEnabled = try? container.decode(Bool.self, forKey: .numberHighlightEnabled)
    }
}

@MainActor
protocol AppSettingsStorage {
    func load() throws -> AppSettingsSnapshot?
    func save(_ snapshot: AppSettingsSnapshot) throws
}

@MainActor
final class UserDefaultsAppSettingsStorage: AppSettingsStorage {
    static let storageKey = "com.mayeonn.sudoku.app-settings"

    private let userDefaults: UserDefaults
    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()

    init(userDefaults: UserDefaults) {
        self.userDefaults = userDefaults
    }

    func load() throws -> AppSettingsSnapshot? {
        guard let data = userDefaults.data(forKey: Self.storageKey) else { return nil }
        return try decoder.decode(AppSettingsSnapshot.self, from: data)
    }

    func save(_ snapshot: AppSettingsSnapshot) throws {
        userDefaults.set(try encoder.encode(snapshot), forKey: Self.storageKey)
    }
}

@MainActor
final class TransientAppSettingsStorage: AppSettingsStorage {
    private var snapshot: AppSettingsSnapshot?

    init(snapshot: AppSettingsSnapshot? = nil) {
        self.snapshot = snapshot
    }

    func load() throws -> AppSettingsSnapshot? {
        snapshot
    }

    func save(_ snapshot: AppSettingsSnapshot) throws {
        self.snapshot = snapshot
    }
}
