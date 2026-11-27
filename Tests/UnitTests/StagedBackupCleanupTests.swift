import XCTest
@testable import Keya_Authenticator

@MainActor
final class StagedBackupCleanupTests: XCTestCase {
    private var stagingFolder: URL!

    override func setUpWithError() throws {
        try super.setUpWithError()
        stagingFolder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: stagingFolder, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: stagingFolder)
        stagingFolder = nil
        try super.tearDownWithError()
    }

    private func stage(_ name: String) throws -> URL {
        let url = stagingFolder.appendingPathComponent(name)
        try Data("{}".utf8).write(to: url)
        return url
    }

    private func stageBackupCopies() throws -> [URL] {
        let names = ExportImportViewModel(tokenStore: TokenStore(), settings: AppSettings())
        return try [stage(names.defaultExportFilename), stage(names.defaultEncryptedExportFilename)]
    }

    private func assertRemoved(_ urls: [URL], file: StaticString = #filePath, line: UInt = #line) {
        for url in urls {
            XCTAssertFalse(FileManager.default.fileExists(atPath: url.path),
                           "\(url.lastPathComponent) must not stay in tmp", file: file, line: line)
        }
    }

    func testCancelledExportRemovesStagedBackupCopies() throws {
        let copies = try stageBackupCopies()
        let other = try stage("coverage.profraw")
        let viewModel = ExportImportViewModel(tokenStore: TokenStore(), settings: AppSettings())
        viewModel.announce = { _ in }

        viewModel.handleExportResult(.failure(CocoaError(.userCancelled)))

        assertRemoved(copies)
        XCTAssertTrue(FileManager.default.fileExists(atPath: other.path), "Only backup copies are removed")
    }

    func testFinishedExportRemovesStagedBackupCopies() throws {
        let copies = try stageBackupCopies()
        let viewModel = ExportImportViewModel(tokenStore: TokenStore(), settings: AppSettings())

        viewModel.handleExportResult(.success(URL(fileURLWithPath: "/exported.json")))

        assertRemoved(copies)
    }

    func testLaunchRemovesStagedBackupCopies() throws {
        let copies = try stageBackupCopies()
        let coordinator = AppCoordinator(
            tokenStore: TokenStore(),
            authenticationManager: AuthenticationManager(),
            settings: AppSettings()
        )

        coordinator.determineInitialState()

        assertRemoved(copies)
    }
}
