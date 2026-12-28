import SwiftUI

@Observable
final class AppSettings {
    var language: Language = .korean
    var theme: Theme = .system
    var soundEnabled: Bool = true
    var hapticEnabled: Bool = true
    var errorMode: ErrorMode = .immediate
    var errorLimitEnabled: Bool = true
    var numberHighlightEnabled: Bool = true

    /// 표시 언어.
    /// `CaseIterable`은 힌트 문안 전수 테스트(`HintTechniqueCopyTests`)가 언어를 순회해
    /// 언어가 추가될 때 빈 문안이 조용히 배포되는 것을 막기 위해 채택한다.
    enum Language: CaseIterable { case korean, english }
    enum Theme { case light, dark, system }
    enum ErrorMode: Equatable { case immediate, manual }
}
