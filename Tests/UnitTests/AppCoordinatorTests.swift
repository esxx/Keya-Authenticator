import Security
import XCTest
@testable import Keya_Authenticator

final class AppCoordinatorTests: XCTestCase {

    override func setUp() {
        super.setUp()
        cleanKeychain()
    }

    override func tearDown() {
        cleanKeychain()
        super.tearDown()
    }

    private func cleanKeychain() {
        try? KeychainManager.deleteAllTokens()
        try? KeychainManager.deletePIN()
        KeychainManager.deleteSecuritySettings()
        try? KeychainManager.deleteLockoutState(account: KeychainManager.pinLockoutAccount)
        KeychainManager.testFailLoad = false
    }

    // MARK: - Lock on return from background

    @MainActor
    private func makeUnlockedCoordinator() throws -> AppCoordinator {
        try KeychainManager.savePIN("123456")
        try KeychainManager.saveSecuritySettings(
            KeychainManager.SecuritySettings(
                isAuthenticationEnabled: true,
                useBiometricAuthentication: false,
                lockGracePeriod: 30
            )
        )
        KeychainManager.deleteBackgroundTimestamp()
        let coordinator = AppCoordinator(
            tokenStore: TokenStore(),
            authenticationManager: AuthenticationManager(),
            settings: AppSettings()
        )
        coordinator.determineInitialState()
        coordinator.completeUnlock()
        XCTAssertEqual(coordinator.appState, .main)
        return coordinator
    }

    @MainActor
    func testReturnFromBackground_afterGracePeriod_locks() throws {
        let coordinator = try makeUnlockedCoordinator()
        let start = ContinuousClock.now
        coordinator.now = { start }
        coordinator.handleAppBackground()
        coordinator.now = { start + .seconds(31) }
        coordinator.handleAppBecameActive()
        XCTAssertEqual(coordinator.appState, .appUnlock)
    }

    @MainActor
    func testReturnFromBackground_justUnderGracePeriod_doesNotLock() throws {
        let coordinator = try makeUnlockedCoordinator()
        let start = ContinuousClock.now
        coordinator.now = { start }
        coordinator.handleAppBackground()
        coordinator.now = { start + .seconds(29) }
        coordinator.handleAppBecameActive()
        XCTAssertEqual(coordinator.appState, .main)
    }

    @MainActor
    func testBecomingActiveWithoutBackground_doesNotLock() throws {
        let coordinator = try makeUnlockedCoordinator()
        coordinator.handleAppBecameActive()
        XCTAssertEqual(coordinator.appState, .main, "Control Center or an alert must not lock the app")
    }

    @MainActor
    func testReturnFromBackground_withinGracePeriod_doesNotLock() throws {
        let coordinator = try makeUnlockedCoordinator()
        coordinator.handleAppBackground()
        coordinator.handleAppBecameActive()
        XCTAssertEqual(coordinator.appState, .main)
    }

    @MainActor
    func testBecomingActiveInMainRetriesFailedLoad() throws {
        try KeychainManager.saveToken(Token(name: "Kept", secret: Data("retry-load-secret-1".utf8)))
        let tokenStore = TokenStore()
        let coordinator = AppCoordinator(
            tokenStore: tokenStore,
            authenticationManager: AuthenticationManager(),
            settings: AppSettings()
        )
        coordinator.completeUnlock()
        XCTAssertEqual(coordinator.appState, .main)
        KeychainManager.testFailLoad = true
        XCTAssertThrowsError(try tokenStore.load())
        KeychainManager.testFailLoad = false

        coordinator.handleAppBecameActive()

        XCTAssertFalse(tokenStore.isLocked)
        XCTAssertEqual(tokenStore.tokens.map(\.name), ["Kept"])
    }

    @MainActor
    func testBecomingActiveWhenRetryFailsShowsTheError() throws {
        let tokenStore = TokenStore()
        let coordinator = AppCoordinator(
            tokenStore: tokenStore,
            authenticationManager: AuthenticationManager(),
            settings: AppSettings()
        )
        coordinator.completeUnlock()
        KeychainManager.testFailLoad = true
        XCTAssertThrowsError(try tokenStore.load())

        coordinator.handleAppBecameActive()

        XCTAssertTrue(tokenStore.isLocked)
        XCTAssertNotNil(coordinator.mainContentViewModel.operationErrorMessage)
    }

    // MARK: - Reset

    @MainActor
    func testResetEverything_dismissesPresentedContent() throws {
        try KeychainManager.savePIN("123456")
        let tokenStore = TokenStore()
        let token = Token(name: "Open", secret: Data("dismiss-test-secret-1".utf8))
        try tokenStore.add([token])
        let coordinator = AppCoordinator(
            tokenStore: tokenStore,
            authenticationManager: AuthenticationManager(),
            settings: AppSettings()
        )
        coordinator.mainContentViewModel.showingSettings = true
        coordinator.mainContentViewModel.selectedTokenForEdit = token

        try coordinator.resetEverything()

        XCTAssertFalse(coordinator.mainContentViewModel.showingSettings)
        XCTAssertNil(coordinator.mainContentViewModel.selectedTokenForEdit)
    }

    @MainActor
    func testResetEverything_deletesTokensAndPIN_andOpensPINSetup() throws {
        try KeychainManager.savePIN("123456")
        let tokenStore = TokenStore()
        let secret = Data("reset-test-secret-1".utf8)
        try tokenStore.add([Token(name: "A", secret: secret), Token(name: "B", secret: secret + Data([1]))])

        let coordinator = AppCoordinator(
            tokenStore: tokenStore,
            authenticationManager: AuthenticationManager(),
            settings: AppSettings()
        )
        try coordinator.resetEverything()

        XCTAssertEqual(coordinator.appState, .pinSetup)
        XCTAssertTrue(tokenStore.tokens.isEmpty)
        XCTAssertTrue(try KeychainManager.loadAllTokens().isEmpty)
        XCTAssertEqual(KeychainManager.pinPresence(), .notSet)
    }

    @MainActor
    func testResetEverything_keepsInstallSentinel() throws {
        let sentinelQuery: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: Constants.keychainService,
            kSecAttrAccount as String: "app.installSentinel",
        ]
        SecItemDelete(sentinelQuery as CFDictionary)
        var addQuery = sentinelQuery
        addQuery[kSecValueData as String] = Data([1])
        addQuery[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        XCTAssertEqual(SecItemAdd(addQuery as CFDictionary, nil), errSecSuccess)

        let tokenStore = TokenStore()
        let coordinator = AppCoordinator(
            tokenStore: tokenStore,
            authenticationManager: AuthenticationManager(),
            settings: AppSettings()
        )
        try coordinator.resetEverything()

        XCTAssertEqual(SecItemCopyMatching(sentinelQuery as CFDictionary, nil), errSecSuccess,
                       "Reset must keep the install sentinel")
    }

    // MARK: - Pending URL on no-auth path

    func testDetermineInitialState_noAuth_consumesPendingURL() throws {
        try KeychainManager.savePIN("123456")
        try KeychainManager.saveSecuritySettings(
            KeychainManager.SecuritySettings(
                isAuthenticationEnabled: false,
                useBiometricAuthentication: false,
                lockGracePeriod: nil
            )
        )

        let coordinator = AppCoordinator(
            tokenStore: TokenStore(),
            authenticationManager: AuthenticationManager(),
            settings: AppSettings()
        )

        let url = URL(string: "otpauth://totp/Test:user@example.com?secret=JBSWY3DPEHPK3PXP")!
        coordinator.handleIncomingURL(url)

        coordinator.determineInitialState()

        XCTAssertTrue(
            coordinator.mainContentViewModel.showingAddSheet,
            "Add sheet must open after URL-triggered cold launch when auth is disabled"
        )
        XCTAssertNotNil(
            coordinator.mainContentViewModel.pendingOTPAuthURI,
            "Pending URI must be forwarded to the add sheet"
        )
    }

    func testDetermineInitialState_noAuth_consumesUppercaseSchemeURL() throws {
        try KeychainManager.savePIN("123456")
        try KeychainManager.saveSecuritySettings(
            KeychainManager.SecuritySettings(
                isAuthenticationEnabled: false,
                useBiometricAuthentication: false,
                lockGracePeriod: nil
            )
        )

        let coordinator = AppCoordinator(
            tokenStore: TokenStore(),
            authenticationManager: AuthenticationManager(),
            settings: AppSettings()
        )

        let url = URL(string: "OTPAUTH://totp/Test:user@example.com?secret=JBSWY3DPEHPK3PXP")!
        coordinator.handleIncomingURL(url)

        coordinator.determineInitialState()

        XCTAssertTrue(
            coordinator.mainContentViewModel.showingAddSheet,
            "Add sheet must open after URL-triggered cold launch when auth is disabled"
        )
        XCTAssertNotNil(
            coordinator.mainContentViewModel.pendingOTPAuthURI,
            "Pending URI must be forwarded to the add sheet"
        )
    }

    func testDetermineInitialState_noAuth_noPendingURL_doesNotOpenSheet() throws {
        try KeychainManager.savePIN("123456")
        try KeychainManager.saveSecuritySettings(
            KeychainManager.SecuritySettings(
                isAuthenticationEnabled: false,
                useBiometricAuthentication: false,
                lockGracePeriod: nil
            )
        )

        let coordinator = AppCoordinator(
            tokenStore: TokenStore(),
            authenticationManager: AuthenticationManager(),
            settings: AppSettings()
        )

        coordinator.determineInitialState()

        XCTAssertFalse(
            coordinator.mainContentViewModel.showingAddSheet,
            "Add sheet must not open when there is no pending URL"
        )
    }
}
