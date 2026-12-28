// sudoku

import Foundation

struct AppSettingsSnapshot: Codable, Equatable {
    static let currentVersion = 1

    let version: Int
    let languageRaw: String?
    let themeRaw: String?
    let soundEnabled: Bool?
    let hapticEnabled: Bool?
    let errorModeRaw: String?
    let errorLimitEnabled: Bool?
    let numberHighlightEnabled: Bool?

    init(
        version: Int = Self.currentVersion,
        languageRaw: String?,
        themeRaw: String?,
        soundEnabled: Bool?,
        hapticEnabled: Bool?,
        errorModeRaw: String?,
        errorLimitEnabled: Bool?,
        numberHighlightEnabled: Bool?
    ) {
        self.version = version
        self.languageRaw = languageRaw
        self.themeRaw = themeRaw
        self.soundEnabled = soundEnabled
        self.hapticEnabled = hapticEnabled
        self.errorModeRaw = errorModeRaw
        self.errorLimitEnabled = errorLimitEnabled
        self.numberHighlightEnabled = numberHighlightEnabled
    }

    private enum CodingKeys: String, CodingKey {
        case version
        case languageRaw
        case themeRaw
        case soundEnabled
        case hapticEnabled
        case errorModeRaw
        case errorLimitEnabled
        case numberHighlightEnabled
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        version = (try? container.decode(Int.self, forKey: .version)) ?? 0
        languageRaw = try? container.decode(String.self, forKey: .languageRaw)
        themeRaw = try? container.decode(String.self, forKey: .themeRaw)
        soundEnabled = try? container.decode(Bool.self, forKey: .soundEnabled)
        hapticEnabled = try? container.decode(Bool.self, forKey: .hapticEnabled)
        errorModeRaw = try? container.decode(String.self, forKey: .errorModeRaw)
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
