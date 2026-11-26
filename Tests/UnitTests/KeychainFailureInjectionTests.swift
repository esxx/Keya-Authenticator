import XCTest
@testable import Keya_Authenticator

@MainActor
final class KeychainFailureInjectionTests: XCTestCase {

    // MARK: - Setup

    override func setUp() {
        super.setUp()
        resetFailureHooks()
        try? KeychainManager.deleteAllTokens()
        try? KeychainManager.deletePIN()
        try? KeychainManager.deleteLockoutState(account: KeychainManager.pinLockoutAccount)
        KeychainManager.deleteSecuritySettings()
        KeychainManager.deleteBiometricFingerprint()
    }

    override func tearDown() {
        resetFailureHooks()
        try? KeychainManager.deleteAllTokens()
        try? KeychainManager.deletePIN()
        try? KeychainManager.deleteLockoutState(account: KeychainManager.pinLockoutAccount)
        KeychainManager.deleteSecuritySettings()
        KeychainManager.deleteBiometricFingerprint()
        super.tearDown()
    }

    private func resetFailureHooks() {
        KeychainManager.testFailSaveTokenIDs = []
        KeychainManager.testFailDeleteAfterCount = nil
        KeychainManager.testFailSaveLockoutState = false
    }

    private func makeToken(_ name: String) -> Token {
        var secret = Data(name.utf8)
        while secret.count < 20 {
            secret.append(0xEF)
        }
        return Token(
            name: name,
            issuer: "Test",
            secret: secret,
            algorithm: .sha1,
            digits: 6,
            type: .totp,
            period: 30
        )
    }

    // MARK: - deleteAllTokens

    func testDeleteAllWithoutInjectionRemovesEveryToken() throws {
        try KeychainManager.saveToken(makeToken("A"))
        try KeychainManager.saveToken(makeToken("B"))
        try KeychainManager.saveToken(makeToken("C"))

        try KeychainManager.deleteAllTokens()

        XCTAssertTrue(try KeychainManager.loadAllTokens().isEmpty)
    }

    func testDeleteAllStopsAfterInjectedFailure() throws {
        try KeychainManager.saveToken(makeToken("A"))
        try KeychainManager.saveToken(makeToken("B"))
        try KeychainManager.saveToken(makeToken("C"))
        KeychainManager.testFailDeleteAfterCount = 1

        XCTAssertThrowsError(try KeychainManager.deleteAllTokens())
        XCTAssertEqual(try KeychainManager.loadAllTokens().count, 2)
    }

    // MARK: - saveToken

    func testAddLeavesEarlierTokenWhenLaterSaveFails() throws {
        let first = makeToken("First")
        let second = makeToken("Second")
        KeychainManager.testFailSaveTokenIDs = [second.id]
        let store = TokenStore()

        XCTAssertThrowsError(try store.add([first, second]))

        XCTAssertEqual(try KeychainManager.loadAllTokens().map(\.id), [first.id])
    }

    // MARK: - saveLockoutState

    func testFailedLockoutSavesStillCountTowardLockout() throws {
        try KeychainManager.savePIN("123456")
        KeychainManager.testFailSaveLockoutState = true
        let manager = AuthenticationManager()

        for _ in 0 ..< 5 {
            XCTAssertThrowsError(try manager.authenticateWithPIN("000000"))
        }

        let stored = try KeychainManager.loadLockoutState(account: KeychainManager.pinLockoutAccount)
        XCTAssertEqual(stored.failedAttempts, 0, "Nothing reached the Keychain")
        XCTAssertThrowsError(try manager.authenticateWithPIN("123456")) { error in
            guard case AuthenticationManager.AuthenticationError.pinLocked = error else {
                return XCTFail("Expected pinLocked, got \(error)")
            }
        }
    }
}
