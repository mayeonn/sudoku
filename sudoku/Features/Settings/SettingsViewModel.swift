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
                message: "저장된 게임을 확인하지 못했습니다. 설정은 변경되지 않았습니다."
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
                message: "진행 중인 게임을 삭제하지 못했습니다. 설정은 변경되지 않았습니다."
            )
        }
    }

    func dismissAlert() {
        presentedAlert = nil
    }
}
