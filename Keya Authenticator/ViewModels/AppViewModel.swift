import Foundation
import SwiftUI

@Observable
final class AppCoordinator {
    nonisolated deinit {}

    // MARK: - Dependencies

    private let tokenStore: TokenStore
    private let authenticationManager: AuthenticationManager
    private let settings: AppSettings

    // MARK: - Published Properties

    var appState: AppState = .loading
    var showPrivacyOverlay = false
    private var pendingIncomingURL: URL?
    private var backgroundedAt: ContinuousClock.Instant?
    @ObservationIgnored var now: () -> ContinuousClock.Instant = { ContinuousClock.now }
    #if DEBUG
        private static var didResetForUITest = false
    #endif

    // MARK: - Child ViewModels

    var mainContentViewModel: MainContentViewModel

    // MARK: - App State

    enum AppState {
        case loading
        case pinSetup
        case appUnlock
        case main
    }

    // MARK: - Initialization

    init(tokenStore: TokenStore, authenticationManager: AuthenticationManager, settings: AppSettings) {
        self.tokenStore = tokenStore
        self.authenticationManager = authenticationManager
        self.settings = settings
        mainContentViewModel = MainContentViewModel(
            tokenStore: tokenStore,
            authenticationManager: authenticationManager,
            settings: settings
        )
    }

    // MARK: - App Lifecycle

    func determineInitialState() {
        #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("-UITestResetState"), !Self.didResetForUITest {
                Self.didResetForUITest = true
                do {
                    try authenticationManager.performReset(tokenStore: tokenStore, settings: settings)
                } catch {
                    assertionFailure("UI test reset failed: \(error)")
                }
            }
        #endif
        StagedBackupCleaner.removeStagedCopies()
        if !KeychainManager.isPINSet() {
            appState = .pinSetup
        } else if settings.isAuthenticationEnabled {
            checkGracePeriodAndLock()
            appState = .appUnlock
        } else {
            do { try tokenStore.load() } catch {}
            appState = .main
            processPendingURL()
        }
    }

    func handleAppBackground() {
        backgroundedAt = now()

        if settings.isAuthenticationEnabled, settings.lockGracePeriod == 0 {
            performLock()
        }

        showPrivacyOverlay = true
    }

    func handleAppBecameActive() {
        checkGracePeriodAndLock()
        if appState == .main, tokenStore.isLocked {
            do {
                try tokenStore.load()
            } catch {
                mainContentViewModel.operationErrorMessage = error.localizedDescription
            }
        }

        withAnimation(.easeInOut(duration: 0.25)) {
            showPrivacyOverlay = false
        }
    }

    private func checkGracePeriodAndLock() {
        defer { backgroundedAt = nil }
        guard let backgroundedAt else { return }
        if settings.isAuthenticationEnabled, now() - backgroundedAt >= .seconds(settings.lockGracePeriod) {
            performLock()
        }
    }

    private func performLock() {
        guard settings.isAuthenticationEnabled, appState == .main else { return }
        if let uri = mainContentViewModel.pendingOTPAuthURI, let url = URL(string: uri) {
            pendingIncomingURL = url
        }
        mainContentViewModel.dismissPresentedContent()
        tokenStore.clear()
        withAnimation {
            appState = .appUnlock
        }
    }

    // MARK: - State Transitions

    func completePINSetup() {
        settings.isAuthenticationEnabled = true
        do { try tokenStore.load() } catch {}
        withAnimation { appState = .main }
        processPendingURL()
    }

    func completeUnlock() {
        do { try tokenStore.load() } catch {}
        withAnimation { appState = .main }
        processPendingURL()
    }

    func handleIncomingURL(_ url: URL) {
        guard url.scheme?.lowercased() == "otpauth" else { return }
        if appState == .main {
            mainContentViewModel.openAddSheet(prefillURI: url.absoluteString)
        } else {
            pendingIncomingURL = url
        }
    }

    private func processPendingURL() {
        guard let url = pendingIncomingURL else { return }
        pendingIncomingURL = nil
        mainContentViewModel.openAddSheet(prefillURI: url.absoluteString)
    }

    // MARK: - Reset Everything

    func resetEverything() throws {
        #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("-UITestFailReset") {
                throw TokenError.keychainError(String(localized: "Your tokens couldn't be deleted. Please try again."))
            }
        #endif
        try authenticationManager.performReset(tokenStore: tokenStore, settings: settings)
        mainContentViewModel.dismissPresentedContent()
        withAnimation { appState = .pinSetup }
    }
}
