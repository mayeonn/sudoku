import Observation

@MainActor
@Observable
final class AppSettings {
    // 언어는 앱이 소유하지 않는다(10-4 (C) 결정). iOS 13+의 앱별 언어 설정이 번들 locale을
    // 결정하고, `Text`·`String(localized:)`가 모두 그 locale을 따른다. 앱 내 언어 상태·override를
    // 두면 "앱이 아는 언어"와 "번들이 쓰는 언어" 두 소스가 생겨 어긋나므로 두지 않는다.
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
            themeRaw: theme.rawValue,
            soundEnabled: soundEnabled,
            hapticEnabled: hapticEnabled,
            errorModeRaw: errorMode.rawValue,
            errorLimitEnabled: errorLimitEnabled,
            numberHighlightEnabled: numberHighlightEnabled
        )
    }
}
