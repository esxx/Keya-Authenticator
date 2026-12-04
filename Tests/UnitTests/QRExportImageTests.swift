import CoreImage
import XCTest
@testable import Keya_Authenticator

@MainActor
final class QRExportImageTests: XCTestCase {

    private var tokenStore: TokenStore!

    override func setUp() {
        super.setUp()
        try? KeychainManager.deleteAllTokens()
        UserDefaults.standard.removeObject(forKey: "tokenSortOrder")
        tokenStore = TokenStore()
    }

    override func tearDown() {
        try? KeychainManager.deleteAllTokens()
        UserDefaults.standard.removeObject(forKey: "tokenSortOrder")
        tokenStore = nil
        super.tearDown()
    }

    private func makeToken(_ index: Int, namePadding: Int = 0) -> Token {
        Token(name: "user\(index)@example.com" + String(repeating: "x", count: namePadding), issuer: "Сервис \(index)",
              secret: Data((0 ..< 20).map { UInt8(($0 * 7 + index) % 256) }))
    }

    private func exportedImages(_ tokens: [Token]) throws -> [CGImage] {
        try tokenStore.add(tokens)
        let viewModel = MigrationQRExportViewModel(tokenStore: tokenStore)
        viewModel.generate()
        XCTAssertNil(viewModel.errorMessage)
        return try viewModel.qrImages.map { try XCTUnwrap($0.cgImage) }
    }

    private func decoded(_ image: CGImage) throws -> String {
        let detector = try XCTUnwrap(CIDetector(ofType: CIDetectorTypeQRCode, context: nil,
                                                options: [CIDetectorAccuracy: CIDetectorAccuracyHigh]))
        let code = try XCTUnwrap(detector.features(in: CIImage(cgImage: image)).first as? CIQRCodeFeature)
        return try XCTUnwrap(code.messageString)
    }

    private func assertFitsTheScreen(_ image: CGImage, line: UInt = #line) {
        XCTAssertEqual(image.width, image.height, line: line)
        XCTAssertGreaterThanOrEqual(image.width, 840, "280 points at 3x", line: line)
        XCTAssertLessThanOrEqual(image.width, 1400, line: line)
    }

    private func assertRoundTrip(_ tokens: [Token], codes: Int, line: UInt = #line) throws {
        let images = try exportedImages(tokens)
        XCTAssertEqual(images.count, codes, line: line)
        let read = try images.flatMap { try XCTUnwrap(TokenIntake.tokens(fromMigration: decoded($0))).tokens }
        XCTAssertEqual(read.map(\.name), tokens.map(\.name), line: line)
        XCTAssertEqual(read.map(\.issuer), tokens.map(\.issuer), line: line)
        XCTAssertEqual(read.map(\.secret), tokens.map(\.secret), line: line)
    }

    func testExportedCodesAreSizedForTheScreen() throws {
        let images = try exportedImages((0 ..< 21).map { makeToken($0) })
        XCTAssertEqual(images.count, 3)
        images.forEach { assertFitsTheScreen($0) }
    }

    func testSingleTokenCodeIsSizedForTheScreen() throws {
        let token = makeToken(1)
        let viewModel = QRExportViewModel(token: token)
        let image = try XCTUnwrap(viewModel.qrImage?.cgImage)
        assertFitsTheScreen(image)
        XCTAssertEqual(try decoded(image), viewModel.otpauthURI)
    }

    func testExportedCodesCarryEveryToken() throws {
        try assertRoundTrip((0 ..< 21).map { makeToken($0) }, codes: 3)
    }

    func testDensestCodeStillReads() throws {
        try assertRoundTrip((0 ..< 10).map { makeToken($0, namePadding: 70) }, codes: 1)
    }
}
