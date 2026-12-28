import Observation

@MainActor
@Observable
final class AppSettings {
    var language: Language {
        didSet { persistIfChanged(from: oldValue, to: language) }
    }
    var theme: Theme {
        didSet { persistIfChanged(from: oldValue, to: theme) }
    }
    var soundEnabled: Bool {
        didSet { persistIfChanged(from: oldValue, to: soundEnabled) }
    }
    var hapticEnabled: Bool {
        didSet { persistIfChanged(from: oldValue, to: hapticEnabled) }
    }
    var errorMode: ErrorMode {
        didSet { persistIfChanged(from: oldValue, to: errorMode) }
    }
    var errorLimitEnabled: Bool {
        didSet { persistIfChanged(from: oldValue, to: errorLimitEnabled) }
    }
    var numberHighlightEnabled: Bool {
        didSet { persistIfChanged(from: oldValue, to: numberHighlightEnabled) }
    }

    @ObservationIgnored private let storage: any AppSettingsStorage

    init(storage: any AppSettingsStorage) {
        self.storage = storage

        let snapshot: AppSettingsSnapshot?
        do {
            let loaded = try storage.load()
            snapshot = loaded?.version == AppSettingsSnapshot.currentVersion ? loaded : nil
        } catch {
            snapshot = nil
        }

        language = snapshot.flatMap { Language(rawValue: $0.languageRaw ?? "") } ?? .korean
        theme = snapshot.flatMap { Theme(rawValue: $0.themeRaw ?? "") } ?? .system
        soundEnabled = snapshot?.soundEnabled ?? true
        hapticEnabled = snapshot?.hapticEnabled ?? true
        errorMode = snapshot.flatMap { ErrorMode(rawValue: $0.errorModeRaw ?? "") } ?? .immediate
        errorLimitEnabled = snapshot?.errorLimitEnabled ?? true
        numberHighlightEnabled = snapshot?.numberHighlightEnabled ?? true
    }

    static func transient() -> AppSettings {
        AppSettings(storage: TransientAppSettingsStorage())
    }

    enum Language: String, Codable, CaseIterable {
        case korean
        case english
    }

    enum Theme: String, Codable, CaseIterable {
        case system
        case light
        case dark
    }

    enum ErrorMode: String, Codable, CaseIterable {
        case immediate
        case manual
    }

    private func persistIfChanged<Value: Equatable>(from oldValue: Value, to newValue: Value) {
        guard oldValue != newValue else { return }
        try? storage.save(snapshot)
    }

    private var snapshot: AppSettingsSnapshot {
        AppSettingsSnapshot(
            languageRaw: language.rawValue,
            themeRaw: theme.rawValue,
            soundEnabled: soundEnabled,
            hapticEnabled: hapticEnabled,
            errorModeRaw: errorMode.rawValue,
            errorLimitEnabled: errorLimitEnabled,
            numberHighlightEnabled: numberHighlightEnabled
        )
    }
}
