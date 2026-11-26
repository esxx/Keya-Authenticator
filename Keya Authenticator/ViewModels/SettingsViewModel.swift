import Foundation

@Observable
final class SettingsViewModel {
    nonisolated deinit {}

    var requiresPIN: Bool {
        KeychainManager.isPINSet()
    }
}
