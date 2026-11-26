import Security
import XCTest
@testable import Keya_Authenticator

final class KeychainMigrationTests: XCTestCase {

    // MARK: - Helpers

    override func setUp() {
        super.setUp()
        try? KeychainManager.deleteAllTokens()
    }

    override func tearDown() {
        try? KeychainManager.deleteAllTokens()
        super.tearDown()
    }

    private func makeToken(name: String = "Test Token") -> Token {
        var secret = Data(name.utf8)
        while secret.count < 20 { secret.append(0xEF) }
        return Token(
            name: name,
            issuer: "Example",
            secret: secret,
            algorithm: .sha1,
            digits: 6,
            type: .totp,
            period: 30
        )
    }

    // MARK: - saveToken writes in place

    func testSaveToken_sameIDUpdatesExistingItemInPlace() throws {
        var token = makeToken(name: "Before")
        try KeychainManager.saveToken(token)
        token.name = "After"
        try KeychainManager.saveToken(token)

        let loaded = try KeychainManager.loadAllTokens()
        XCTAssertEqual(loaded.count, 1)
        XCTAssertEqual(loaded.first?.id, token.id)
        XCTAssertEqual(loaded.first?.name, "After")
    }

    func testSaveToken_newIDCreatesItem() throws {
        let token = makeToken()
        try KeychainManager.saveToken(token)

        let loaded = try KeychainManager.loadAllTokens()
        XCTAssertEqual(loaded.map(\.id), [token.id])
    }
}
