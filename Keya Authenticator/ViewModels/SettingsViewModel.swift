import Foundation

@Observable
final class SettingsViewModel {
    nonisolated deinit {}

    private let settings: AppSettings

    init(settings: AppSettings) {
        self.settings = settings
    }

    var appLockRequiresPIN: Bool {
        settings.isAuthenticationEnabled && KeychainManager.isPINSet()
    }

    var dataActionsRequirePIN: Bool {
        KeychainManager.isPINSet()
    }
}
