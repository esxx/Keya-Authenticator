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
        KeychainManager.testFailDeleteNumber = nil
        KeychainManager.testFailSaveLockoutState = false
        KeychainManager.testFailLoad = false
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

    func testDeleteAllKeepsGoingAfterOneFailedItem() throws {
        try KeychainManager.saveToken(makeToken("A"))
        try KeychainManager.saveToken(makeToken("B"))
        try KeychainManager.saveToken(makeToken("C"))
        try KeychainManager.savePIN("123456")
        KeychainManager.testFailDeleteNumber = 1

        XCTAssertThrowsError(try KeychainManager.deleteAllTokens())
        XCTAssertEqual(try KeychainManager.loadAllTokens().count, 1, "Only the failed item is left")
        XCTAssertTrue(KeychainManager.isPINSet(), "Reserved items are never touched")
    }

    func testFailedDeleteAllWhileLockedKeepsVaultOutOfMemory() throws {
        let store = TokenStore()
        try store.add([makeToken("A"), makeToken("B")])
        store.clear()
        KeychainManager.testFailDeleteNumber = 1

        XCTAssertThrowsError(try store.deleteAll())
        XCTAssertTrue(store.tokens.isEmpty)
        XCTAssertTrue(store.isLocked)
    }

    func testPartialEraseWithFailedReloadCannotRecreateDeletedTokens() throws {
        let store = TokenStore()
        let tokens = [makeToken("A"), makeToken("B")]
        try store.add(tokens)
        KeychainManager.testFailDeleteNumber = 1
        KeychainManager.testFailLoad = true

        XCTAssertThrowsError(try store.deleteAll())
        XCTAssertTrue(store.isLocked)
        for token in tokens {
            XCTAssertThrowsError(try store.update(id: token.id) { $0.isFavorite = true }) { error in
                XCTAssertEqual(error as? TokenStoreError, .vaultLocked)
            }
        }
        KeychainManager.testFailLoad = false
        XCTAssertEqual(try KeychainManager.loadAllTokens().count, 1, "Only the item whose delete failed is left")
    }

    func testFailedFirstLoadLocksStoreAndKeepsVault() throws {
        let live = Token(name: "Counter", secret: Data("load-fail-secret-1".utf8), type: .hotp, period: nil, counter: 42)
        try KeychainManager.saveToken(live)
        var backupCopy = live
        backupCopy.counter = 3
        let store = TokenStore()
        KeychainManager.testFailLoad = true

        XCTAssertThrowsError(try store.load())
        XCTAssertTrue(store.isLocked)
        XCTAssertThrowsError(try store.add([backupCopy])) { error in
            XCTAssertEqual(error as? TokenStoreError, .vaultLocked)
        }
        KeychainManager.testFailLoad = false
        XCTAssertEqual(try KeychainManager.loadAllTokens().first?.counter, 42)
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
