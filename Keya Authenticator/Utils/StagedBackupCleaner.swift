import Foundation
import os

enum StagedBackupCleaner {
    static let filePrefix = "keya-authenticator-backup"

    static func removeStagedCopies(in folder: URL = FileManager.default.temporaryDirectory) {
        let manager = FileManager.default
        let logger = Logger(subsystem: Constants.keychainService, category: "Export")
        guard let enumerator = manager.enumerator(at: folder, includingPropertiesForKeys: nil) else {
            logger.error("Listing the temporary folder failed")
            return
        }
        for case let url as URL in enumerator
            where url.lastPathComponent.hasPrefix(filePrefix) && url.pathExtension == "json"
        {
            do {
                try manager.removeItem(at: url)
            } catch {
                logger.error("Removing a staged backup copy failed: \(error.localizedDescription, privacy: .public)")
            }
        }
    }
}
