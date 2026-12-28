import Observation
import os

@MainActor
@Observable
final class AppSettings {
    // 언어는 앱이 소유하지 않는다(10-4 (C) 결정). iOS 13+의 앱별 언어 설정이 번들 locale을
    // 결정하고, `Text`·`String(localized:)`가 모두 그 locale을 따른다. 앱 내 언어 상태·override를
    // 두면 "앱이 아는 언어"와 "번들이 쓰는 언어" 두 소스가 생겨 어긋나므로 두지 않는다.
    var theme: Theme {
        didSet { persistIfChanged(from: oldValue, to: theme) }
    }
    var hapticEnabled: Bool {
        didSet { persistIfChanged(from: oldValue, to: hapticEnabled) }
    }
    var errorLimitEnabled: Bool {
        didSet { persistIfChanged(from: oldValue, to: errorLimitEnabled) }
    }
    var numberHighlightEnabled: Bool {
        didSet { persistIfChanged(from: oldValue, to: numberHighlightEnabled) }
    }

    @ObservationIgnored private let storage: any AppSettingsStorage
    /// 저장소에 이 빌드가 지원하지 않는 버전의 설정이 있으면 true. 그 payload는 이후 빌드가 복원할
    /// 수 있도록 덮어쓰지 않고, 이번 실행의 변경은 메모리에만 반영한다(비파괴 복원 정책).
    /// 손상된 payload(decode 실패)는 보존 대상이 아니므로 다음 변경에서 현재 포맷으로 교체한다.
    @ObservationIgnored private let preservesUnsupportedStoredSettings: Bool

    private static let logger = Logger(subsystem: "com.mayeonn.sudoku", category: "Persistence")

    init(storage: any AppSettingsStorage) {
        self.storage = storage

        let snapshot: AppSettingsSnapshot?
        var preservesUnsupported = false
        do {
            let loaded = try storage.load()
            if let loaded, loaded.version != AppSettingsSnapshot.currentVersion {
                snapshot = nil
                preservesUnsupported = true
                Self.logger.notice(
                    "Preserving app settings with unsupported version \(loaded.version, privacy: .public)"
                )
            } else {
                snapshot = loaded
            }
        } catch {
            snapshot = nil
        }
        preservesUnsupportedStoredSettings = preservesUnsupported

        theme = snapshot.flatMap { Theme(rawValue: $0.themeRaw ?? "") } ?? .system
        hapticEnabled = snapshot?.hapticEnabled ?? true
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

    private func persistIfChanged<Value: Equatable>(from oldValue: Value, to newValue: Value) {
        guard oldValue != newValue, !preservesUnsupportedStoredSettings else { return }
        try? storage.save(snapshot)
    }

    private var snapshot: AppSettingsSnapshot {
        AppSettingsSnapshot(
            themeRaw: theme.rawValue,
            hapticEnabled: hapticEnabled,
            errorLimitEnabled: errorLimitEnabled,
            numberHighlightEnabled: numberHighlightEnabled
        )
    }
}
