// sudokuTests

import Foundation
import SwiftUI
import Testing

@testable import sudoku

@MainActor
struct AppSettingsTests {
    @Test func emptyStorageUsesDeclaredDefaultsWithoutRepairWrite() {
        let storage = AppSettingsTestStorage()
        let settings = AppSettings(storage: storage)

        #expect(settings.theme == .system)
        #expect(settings.hapticEnabled)
        #expect(settings.errorLimitEnabled)
        #expect(settings.numberHighlightEnabled)
        #expect(storage.saveCallCount == 0)
    }

    @Test func themeMapsToPreferredColorScheme() {
        #expect(AppSettings.Theme.system.preferredColorScheme == nil)
        #expect(AppSettings.Theme.light.preferredColorScheme == .light)
        #expect(AppSettings.Theme.dark.preferredColorScheme == .dark)
    }

    @Test func everySettingRoundTripsAndUnchangedAssignmentsDoNotWrite() {
        let storage = AppSettingsTestStorage()
        let settings = AppSettings(storage: storage)

        settings.theme = .system
        #expect(storage.saveCallCount == 0)

        settings.theme = .dark
        settings.hapticEnabled = false
        settings.errorLimitEnabled = false
        settings.numberHighlightEnabled = false

        #expect(storage.saveCallCount == 4)
        let restored = AppSettings(storage: storage)
        #expect(restored.theme == .dark)
        #expect(!restored.hapticEnabled)
        #expect(!restored.errorLimitEnabled)
        #expect(!restored.numberHighlightEnabled)
    }

    @Test func unknownEnumAndMissingFieldsDefaultIndependently() {
        let storage = TransientAppSettingsStorage(
            snapshot: AppSettingsSnapshot(
                themeRaw: AppSettings.Theme.light.rawValue,
                hapticEnabled: nil,
                errorLimitEnabled: false,
                numberHighlightEnabled: true
            )
        )

        let settings = AppSettings(storage: storage)
        #expect(settings.theme == .light)
        #expect(settings.hapticEnabled)
        #expect(!settings.errorLimitEnabled)
        #expect(settings.numberHighlightEnabled)
    }

    @Test func malformedUnsupportedAndLoadFailureUseDefaultsWithoutOverwritingStorage() {
        let unsupported = AppSettingsTestStorage(
            snapshot: AppSettingsSnapshot(
                version: 99,
                themeRaw: AppSettings.Theme.dark.rawValue,
                hapticEnabled: false,
                errorLimitEnabled: false,
                numberHighlightEnabled: false
            )
        )
        let unsupportedSettings = AppSettings(storage: unsupported)
        #expect(unsupportedSettings.theme == .system)
        #expect(unsupportedSettings.hapticEnabled)
        #expect(unsupported.saveCallCount == 0)

        let failing = AppSettingsTestStorage()
        failing.loadError = AppSettingsTestError.forced
        let failedSettings = AppSettings(storage: failing)
        #expect(failedSettings.theme == .system)
        #expect(failing.saveCallCount == 0)
    }

    @Test func saveFailureKeepsMemoryAndNextMutationPersistsCompleteState() {
        let storage = AppSettingsTestStorage()
        let settings = AppSettings(storage: storage)

        storage.saveError = AppSettingsTestError.forced
        settings.errorLimitEnabled = false
        #expect(!settings.errorLimitEnabled)
        #expect(storage.snapshot == nil)

        storage.saveError = nil
        settings.hapticEnabled = false
        let restored = AppSettings(storage: storage)
        #expect(!restored.errorLimitEnabled)
        #expect(!restored.hapticEnabled)
    }

    @Test func userDefaultsAdapterRoundTripsAndDefaultsWrongTypedFieldOnly() throws {
        let suiteName = "AppSettingsTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let storage = UserDefaultsAppSettingsStorage(userDefaults: defaults)

        let settings = AppSettings(storage: storage)
        settings.theme = .dark
        #expect(AppSettings(storage: storage).theme == .dark)

        let partiallyInvalidJSON = """
            {
              "version": 2,
              "themeRaw": "light",
              "hapticEnabled": false,
              "errorLimitEnabled": "invalid",
              "numberHighlightEnabled": false,
              "futureField": 1
            }
            """
        defaults.set(Data(partiallyInvalidJSON.utf8), forKey: UserDefaultsAppSettingsStorage.storageKey)

        let partiallyRecovered = AppSettings(storage: storage)
        #expect(partiallyRecovered.theme == .light)
        #expect(!partiallyRecovered.hapticEnabled)
        #expect(partiallyRecovered.errorLimitEnabled)
        #expect(!partiallyRecovered.numberHighlightEnabled)
    }

    @Test func malformedUserDefaultsPayloadUsesDefaultsWithoutRepairWrite() throws {
        let suiteName = "AppSettingsMalformedTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let malformed = Data("not-json".utf8)
        defaults.set(malformed, forKey: UserDefaultsAppSettingsStorage.storageKey)

        let settings = AppSettings(
            storage: UserDefaultsAppSettingsStorage(userDefaults: defaults)
        )

        #expect(settings.theme == .system)
        #expect(settings.hapticEnabled)
        #expect(settings.errorLimitEnabled)
        #expect(settings.numberHighlightEnabled)
        #expect(defaults.data(forKey: UserDefaultsAppSettingsStorage.storageKey) == malformed)
    }

    /// 공개 v1 설정 snapshot에는 v1 범위의 설정만 있다(launch scope 6.4).
    @Test func encodedSnapshotContainsOnlyV1SettingKeys() throws {
        let storage = AppSettingsTestStorage()
        let settings = AppSettings(storage: storage)
        settings.theme = .dark

        let encoded = try JSONEncoder().encode(try #require(storage.snapshot))
        let payload = try #require(try JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        #expect(
            Set(payload.keys)
                == ["version", "themeRaw", "hapticEnabled", "errorLimitEnabled", "numberHighlightEnabled"]
        )
        #expect(payload["version"] as? Int == AppSettingsSnapshot.currentVersion)
    }

    @Test func transientStoresDoNotShareValues() {
        let first = AppSettings.transient()
        let second = AppSettings.transient()

        first.theme = .dark
        first.hapticEnabled = false

        #expect(second.theme == .system)
        #expect(second.hapticEnabled)
    }
}

@MainActor
private final class AppSettingsTestStorage: AppSettingsStorage {
    var snapshot: AppSettingsSnapshot?
    var loadError: (any Error)?
    var saveError: (any Error)?
    private(set) var saveCallCount = 0

    init(snapshot: AppSettingsSnapshot? = nil) {
        self.snapshot = snapshot
    }

    func load() throws -> AppSettingsSnapshot? {
        if let loadError { throw loadError }
        return snapshot
    }

    func save(_ snapshot: AppSettingsSnapshot) throws {
        saveCallCount += 1
        if let saveError { throw saveError }
        self.snapshot = snapshot
    }
}

private enum AppSettingsTestError: Error {
    case forced
}
