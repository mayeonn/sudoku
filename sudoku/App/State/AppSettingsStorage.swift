// sudoku

import Foundation

struct AppSettingsSnapshot: Codable, Equatable {
    static let currentVersion = 2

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
        version = (try? container.decode(Int.self, forKey: .version)) ?? 0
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
