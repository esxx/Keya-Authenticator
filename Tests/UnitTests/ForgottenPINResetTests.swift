import LocalAuthentication
import XCTest
@testable import Keya_Authenticator

@MainActor
final class ForgottenPINResetTests: XCTestCase {
    private var reset: ForgottenPINReset!
    private var coordinator: AppCoordinator!

    override func setUp() async throws {
        try await super.setUp()
        try? KeychainManager.deleteAllTokens()
        try? KeychainManager.deletePIN()
        try KeychainManager.savePIN("123456")
        let tokenStore = TokenStore()
        try tokenStore.add([
            Token(name: "A", secret: Data("forgot-pin-secret-a".utf8)),
            Token(name: "B", secret: Data("forgot-pin-secret-b".utf8)),
        ])
        tokenStore.clear()
        coordinator = AppCoordinator(
            tokenStore: tokenStore,
            authenticationManager: AuthenticationManager(),
            settings: AppSettings()
        )
        reset = ForgottenPINReset()
        reset.onResetRequested = { [unowned self] in try coordinator.resetEverything() }
    }

    override func tearDown() async throws {
        KeychainManager.testFailDeleteNumber = nil
        try? KeychainManager.deleteAllTokens()
        try? KeychainManager.deletePIN()
        reset = nil
        coordinator = nil
        try await super.tearDown()
    }

    private func assertVaultIntact(file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(try KeychainManager.loadAllTokens().count, 2, file: file, line: line)
        XCTAssertEqual(KeychainManager.pinPresence(), .set, file: file, line: line)
    }

    func testCancelledOrFailedDeviceAuthenticationKeepsVault() async {
        for code in [LAError.Code.userCancel, .appCancel, .systemCancel, .authenticationFailed, .userFallback] {
            reset.confirmDeviceOwner = { _ in LAError(code) }
            await reset.erase()
        }
        assertVaultIntact()
        XCTAssertNil(reset.message)
    }

    func testMissingDevicePasscodeExplainsAndKeepsVault() async {
        reset.confirmDeviceOwner = { _ in LAError(.passcodeNotSet) }
        await reset.erase()
        assertVaultIntact()
        XCTAssertNotNil(reset.message)
    }

    func testPartialEraseFromInsideTheAppKeepsPINAndReloadsWhatIsLeft() async throws {
        let unlockedStore = TokenStore()
        try unlockedStore.load()
        let mainCoordinator = AppCoordinator(
            tokenStore: unlockedStore,
            authenticationManager: AuthenticationManager(),
            settings: AppSettings()
        )
        reset.onResetRequested = { try mainCoordinator.resetEverything() }
        reset.confirmDeviceOwner = { _ in nil }
        KeychainManager.testFailDeleteNumber = 1

        await reset.erase()

        XCTAssertNotNil(reset.message)
        XCTAssertEqual(KeychainManager.pinPresence(), .set)
        XCTAssertEqual(unlockedStore.tokens.count, 1)
        XCTAssertFalse(unlockedStore.isLocked)
        XCTAssertEqual(try KeychainManager.loadAllTokens().count, 1)
    }

    func testConfirmedDeviceOwnerErasesVault() async throws {
        reset.confirmDeviceOwner = { _ in nil }
        await reset.erase()
        XCTAssertTrue(try KeychainManager.loadAllTokens().isEmpty)
        XCTAssertEqual(KeychainManager.pinPresence(), .notSet)
        XCTAssertEqual(coordinator.appState, .pinSetup)
    }
}
