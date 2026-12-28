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

    enum Language { case korean, english }
    enum Theme { case light, dark, system }
    enum ErrorMode: Equatable { case immediate, manual }
}
