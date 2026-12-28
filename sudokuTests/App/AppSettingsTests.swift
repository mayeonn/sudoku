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

        #expect(settings.language == .korean)
        #expect(settings.theme == .system)
        #expect(settings.soundEnabled)
        #expect(settings.hapticEnabled)
        #expect(settings.errorMode == .immediate)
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

        settings.language = .english
        settings.theme = .dark
        settings.soundEnabled = false
        settings.hapticEnabled = false
        settings.errorMode = .manual
        settings.errorLimitEnabled = false
        settings.numberHighlightEnabled = false

        #expect(storage.saveCallCount == 7)
        let restored = AppSettings(storage: storage)
        #expect(restored.language == .english)
        #expect(restored.theme == .dark)
        #expect(!restored.soundEnabled)
        #expect(!restored.hapticEnabled)
        #expect(restored.errorMode == .manual)
        #expect(!restored.errorLimitEnabled)
        #expect(!restored.numberHighlightEnabled)
    }

    @Test func unknownEnumAndMissingFieldsDefaultIndependently() {
        let storage = TransientAppSettingsStorage(
            snapshot: AppSettingsSnapshot(
                languageRaw: "future-language",
                themeRaw: AppSettings.Theme.light.rawValue,
                soundEnabled: false,
                hapticEnabled: nil,
                errorModeRaw: "future-mode",
                errorLimitEnabled: false,
                numberHighlightEnabled: true
            )
        )

        let settings = AppSettings(storage: storage)
        #expect(settings.language == .korean)
        #expect(settings.theme == .light)
        #expect(!settings.soundEnabled)
        #expect(settings.hapticEnabled)
        #expect(settings.errorMode == .immediate)
        #expect(!settings.errorLimitEnabled)
        #expect(settings.numberHighlightEnabled)
    }

    @Test func malformedUnsupportedAndLoadFailureUseDefaultsWithoutOverwritingStorage() {
        let unsupported = AppSettingsTestStorage(
            snapshot: AppSettingsSnapshot(
                version: 99,
                languageRaw: AppSettings.Language.english.rawValue,
                themeRaw: AppSettings.Theme.dark.rawValue,
                soundEnabled: false,
                hapticEnabled: false,
                errorModeRaw: AppSettings.ErrorMode.manual.rawValue,
                errorLimitEnabled: false,
                numberHighlightEnabled: false
            )
        )
        let unsupportedSettings = AppSettings(storage: unsupported)
        #expect(unsupportedSettings.theme == .system)
        #expect(unsupportedSettings.soundEnabled)
        #expect(unsupported.saveCallCount == 0)

        let failing = AppSettingsTestStorage()
        failing.loadError = AppSettingsTestError.forced
        let failedSettings = AppSettings(storage: failing)
        #expect(failedSettings.language == .korean)
        #expect(failing.saveCallCount == 0)
    }

    @Test func saveFailureKeepsMemoryAndNextMutationPersistsCompleteState() {
        let storage = AppSettingsTestStorage()
        let settings = AppSettings(storage: storage)

        storage.saveError = AppSettingsTestError.forced
        settings.soundEnabled = false
        #expect(!settings.soundEnabled)
        #expect(storage.snapshot == nil)

        storage.saveError = nil
        settings.hapticEnabled = false
        let restored = AppSettings(storage: storage)
        #expect(!restored.soundEnabled)
        #expect(!restored.hapticEnabled)
    }

    @Test func userDefaultsAdapterRoundTripsAndDefaultsWrongTypedFieldOnly() throws {
        let suiteName = "AppSettingsTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let storage = UserDefaultsAppSettingsStorage(userDefaults: defaults)

        let settings = AppSettings(storage: storage)
        settings.language = .english
        settings.theme = .dark
        settings.soundEnabled = false
        #expect(AppSettings(storage: storage).theme == .dark)

        let partiallyInvalidJSON = """
            {
              "version": 1,
              "languageRaw": "english",
              "themeRaw": "light",
              "soundEnabled": "invalid",
              "hapticEnabled": false,
              "errorModeRaw": "immediate",
              "errorLimitEnabled": false,
              "numberHighlightEnabled": true,
              "futureField": 1
            }
            """
        defaults.set(Data(partiallyInvalidJSON.utf8), forKey: UserDefaultsAppSettingsStorage.storageKey)

        let partiallyRecovered = AppSettings(storage: storage)
        #expect(partiallyRecovered.language == .english)
        #expect(partiallyRecovered.theme == .light)
        #expect(partiallyRecovered.soundEnabled)
        #expect(!partiallyRecovered.hapticEnabled)
        #expect(!partiallyRecovered.errorLimitEnabled)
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

        #expect(settings.language == .korean)
        #expect(settings.theme == .system)
        #expect(settings.soundEnabled)
        #expect(settings.hapticEnabled)
        #expect(settings.errorMode == .immediate)
        #expect(settings.errorLimitEnabled)
        #expect(settings.numberHighlightEnabled)
        #expect(defaults.data(forKey: UserDefaultsAppSettingsStorage.storageKey) == malformed)
    }

    @Test func transientStoresDoNotShareValues() {
        let first = AppSettings.transient()
        let second = AppSettings.transient()

        first.theme = .dark
        first.soundEnabled = false

        #expect(second.theme == .system)
        #expect(second.soundEnabled)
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
