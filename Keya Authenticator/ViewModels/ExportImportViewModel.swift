import Accessibility
import Foundation

@Observable
final class ExportImportViewModel {
    nonisolated deinit {}

    // MARK: - Dependencies

    let tokenStore: TokenStore
    let exportImportManager: ExportImportManager
    let settings: AppSettings

    // MARK: - Published Properties

    var exportError: String? {
        didSet {
            if let exportError {
                announce(exportError)
            }
        }
    }

    @ObservationIgnored var announce: (String) -> Void = { AccessibilityNotification.Announcement($0).post() }
    var exportData: Data?
    var showExportPicker = false
    var showMigrationQR = false
    var showExportSuccess = false
    var exportFilename = ""

    var showEncryptedExportSheet = false

    var hasTokens: Bool {
        !tokenStore.tokens.isEmpty
    }

    var unreadableTokenCount: Int {
        tokenStore.unreadableTokenCount
    }

    // MARK: - Initialization

    init(tokenStore: TokenStore, settings: AppSettings) {
        self.tokenStore = tokenStore
        self.settings = settings
        exportImportManager = ExportImportManager(tokenStore: tokenStore)
    }

    // MARK: - Export Functions

    func startJSONExport() {
        exportError = nil
        do {
            exportData = try exportImportManager.exportVault()
            showExportPicker = true
        } catch {
            exportError = error.localizedDescription
        }
    }

    func encryptedVault(password: String) async throws -> Data {
        let plaintext = try exportImportManager.exportVault()
        return try await Task.detached(priority: .userInitiated) {
            try EncryptionService.encrypt(plaintext, password: password)
        }.value
    }

    func handleExportResult(_ result: Result<URL, Error>) {
        StagedBackupCleaner.removeStagedCopies()
        switch result {
        case .success:
            settings.lastBackupDate = Date()
            showExportSuccess = true
        case let .failure(error):
            exportError = error.localizedDescription
        }
    }

    // MARK: - Filename Generation

    var defaultExportFilename: String {
        let df = DateFormatter()
        df.dateFormat = "yyyy-MM-dd"
        return "\(StagedBackupCleaner.filePrefix)-\(df.string(from: Date())).json"
    }

    var defaultEncryptedExportFilename: String {
        let df = DateFormatter()
        df.dateFormat = "yyyy-MM-dd"
        return "\(StagedBackupCleaner.filePrefix)-encrypted-\(df.string(from: Date())).json"
    }
}
