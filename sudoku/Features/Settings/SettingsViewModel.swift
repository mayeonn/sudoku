import Foundation
import Observation

@MainActor
@Observable
final class SettingsViewModel {
    enum PresentedAlert: Identifiable, Equatable {
        case discardProgress(requestedErrorLimitEnabled: Bool)
        case error(message: String)

        var id: String {
            switch self {
            case .discardProgress:
                return "discard-progress"
            case .error:
                return "error"
            }
        }
    }

    private(set) var presentedAlert: PresentedAlert?

    func requestErrorLimitChange(
        to requestedValue: Bool,
        settings: AppSettings,
        progressRepository: any GameProgressRepository
    ) {
        guard requestedValue != settings.errorLimitEnabled else { return }

        do {
            if try progressRepository.loadProgresses().active != nil {
                presentedAlert = .discardProgress(
                    requestedErrorLimitEnabled: requestedValue
                )
            } else {
                settings.errorLimitEnabled = requestedValue
            }
        } catch {
            presentedAlert = .error(
                message: String(localized: "settings.error.loadFailed")
            )
        }
    }

    func confirmErrorLimitChange(
        to requestedValue: Bool,
        settings: AppSettings,
        progressRepository: any GameProgressRepository
    ) {
        presentedAlert = nil
        do {
            try progressRepository.discardActiveProgresses()
            settings.errorLimitEnabled = requestedValue
        } catch {
            presentedAlert = .error(
                message: String(localized: "settings.error.discardFailed")
            )
        }
    }

    func dismissAlert() {
        presentedAlert = nil
    }
}
