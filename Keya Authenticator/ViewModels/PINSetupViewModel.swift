import Accessibility
import Foundation

@Observable
final class PINSetupViewModel {
    nonisolated deinit {}

    enum Step { case enter, confirm }

    private let authenticationManager: AuthenticationManager
    private var firstPIN = ""

    var step: Step = .enter
    var pinText = ""
    var errorMessage: String?
    var shakeTrigger = 0
    @ObservationIgnored var announce: (String) -> Void = { message in
        var text = AttributedString(message)
        text.accessibilitySpeechAnnouncementPriority = .high
        AccessibilityNotification.Announcement(text).post()
    }

    init(authenticationManager: AuthenticationManager) {
        self.authenticationManager = authenticationManager
    }

    func advance() -> Bool {
        switch step {
        case .enter:
            firstPIN = pinText
            pinText = ""
            errorMessage = nil
            step = .confirm
            return false
        case .confirm:
            guard pinText == firstPIN else {
                restart(with: String(localized: "PINs don't match"))
                return false
            }
            do {
                try authenticationManager.setPIN(pinText, confirmPin: pinText)
                return true
            } catch {
                restart(with: String(localized: "Couldn't save your PIN. Please try again."))
                return false
            }
        }
    }

    private func restart(with message: String) {
        errorMessage = message
        announce(message)
        shakeTrigger += 1
        pinText = ""
        firstPIN = ""
        step = .enter
    }
}
