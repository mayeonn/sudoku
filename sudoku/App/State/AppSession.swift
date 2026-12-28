import SwiftUI

@Observable
final class AppSession {
    var isLoggedIn: Bool = false
    var userId: String? = nil
}
