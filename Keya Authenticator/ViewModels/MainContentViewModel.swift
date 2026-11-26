import Accessibility
import Foundation
import SwiftUI

@Observable
final class MainContentViewModel {
    nonisolated deinit {}

    // MARK: - Dependencies

    let tokenStore: TokenStore
    let authenticationManager: AuthenticationManager
    let settings: AppSettings

    // MARK: - Published Properties

    var searchText = ""
    var showingAddSheet = false
    var pendingOTPAuthURI: String?
    var showingSettings = false
    var selectedTokenForEdit: Token?
    var selectedTokenForQR: Token?
    var showCopyToast = false
    @ObservationIgnored var announce: (String) -> Void = { AccessibilityNotification.Announcement($0).post() }
    var tokenPendingDelete: Token?
    var showBackupNudge = false
    var showExportSheet = false
    var showingPINAuthForBackupExport = false
    var operationErrorMessage: String?

    // MARK: - Private State

    private var newTokenIDs: Set<UUID> = []
    private var snapshotIDsBeforeAdd: Set<UUID> = []
    private var reportedUnreadableCount = 0
    private var backupNudgeCheckPending = false

    // MARK: - Computed Properties

    private var filteredTokens: [Token] {
        if searchText.isEmpty {
            if !latinSearchKeys.isEmpty {
                latinSearchKeys.removeAll()
            }
            return tokenStore.tokens
        }
        let latinQuery = Self.latinSearchKey(searchText)
        return tokenStore.tokens.filter { token in
            [token.name, token.issuer, token.groupName].compactMap { $0 }.contains { field in
                field.localizedStandardContains(searchText) ||
                    (!latinQuery.isEmpty && cachedLatinSearchKey(field).localizedStandardContains(latinQuery))
            }
        }
    }

    @ObservationIgnored private var latinSearchKeys: [String: String] = [:]

    private func cachedLatinSearchKey(_ field: String) -> String {
        if let key = latinSearchKeys[field] {
            return key
        }
        let key = Self.latinSearchKey(field)
        latinSearchKeys[field] = key
        return key
    }

    private static func latinSearchKey(_ text: String) -> String {
        let latin = text.applyingTransform(StringTransform("Any-Latin; Latin-ASCII"), reverse: false) ?? text
        return latin.filter { $0.isLetter || $0.isNumber }
    }

    var tokenSections: (favorites: [Token], groups: [TokenGroup]) {
        var favorites: [Token] = []
        var byName: [String: [Token]] = [:]
        var ungrouped: [Token] = []
        for token in filteredTokens {
            if token.isFavorite {
                favorites.append(token)
            } else if let g = token.groupName, !g.isEmpty {
                byName[g, default: []].append(token)
            } else {
                ungrouped.append(token)
            }
        }
        var groups: [TokenGroup] = byName.keys.sorted().map { name in
            TokenGroup(id: name, title: name, tokens: byName[name] ?? [])
        }
        if !ungrouped.isEmpty {
            groups.append(TokenGroup(id: "", title: nil, tokens: ungrouped))
        }
        return (favorites, groups)
    }

    // MARK: - Initialization

    var showsPasscodeNotice = false

    func refreshPasscodeNotice() {
        showsPasscodeNotice = !authenticationManager.isDevicePasscodeSet
    }

    init(tokenStore: TokenStore, authenticationManager: AuthenticationManager, settings: AppSettings) {
        self.tokenStore = tokenStore
        self.authenticationManager = authenticationManager
        self.settings = settings
    }

    // MARK: - Token Operations

    func loadTokens() {
        do {
            try tokenStore.load()
            let unreadable = tokenStore.unreadableTokenCount
            if unreadable > 0, unreadable != reportedUnreadableCount {
                reportedUnreadableCount = unreadable
                operationErrorMessage = String(
                    localized: "Some tokens couldn't be read and aren't shown (\(unreadable)). Your other tokens are not affected."
                )
            }
        } catch {
            operationErrorMessage = error.localizedDescription
        }
    }

    func deleteToken(_ token: Token) {
        do {
            try tokenStore.delete(id: token.id)
            ClipboardManager.shared.provideHapticFeedback(.medium)
        } catch {
            ClipboardManager.shared.provideHapticFeedback(.error)
            operationErrorMessage = error.localizedDescription
        }
    }

    func incrementCounter(for token: Token) {
        guard token.type == .hotp else { return }
        ClipboardManager.shared.provideHapticFeedback(.medium)
        do {
            try tokenStore.update(id: token.id) { $0.incrementCounter() }
        } catch TokenStoreError.tokenNotFound {
        } catch {
            operationErrorMessage = error.localizedDescription
        }
    }

    func toggleFavorite(_ token: Token) {
        guard let current = tokenStore.tokens.first(where: { $0.id == token.id }) else { return }
        ClipboardManager.shared.provideHapticFeedback(current.isFavorite ? .medium : .success)
        Task { @MainActor in
            do {
                try tokenStore.update(id: token.id) { $0.isFavorite.toggle() }
            } catch TokenStoreError.tokenNotFound {
            } catch {
                operationErrorMessage = error.localizedDescription
            }
        }
    }

    func dismissPresentedContent() {
        showingAddSheet = false
        pendingOTPAuthURI = nil
        showingSettings = false
        selectedTokenForEdit = nil
        selectedTokenForQR = nil
        tokenPendingDelete = nil
        showExportSheet = false
        showingPINAuthForBackupExport = false
        showBackupNudge = false
    }

    func openAddSheet(prefillURI uri: String) {
        if !showingAddSheet {
            captureSnapshotBeforeAdd()
        }
        pendingOTPAuthURI = uri
        showingAddSheet = true
    }

    // MARK: - New Token Tracking

    func trackNewTokens() {
        let added = Set(tokenStore.tokens.map(\.id)).subtracting(snapshotIDsBeforeAdd)
        newTokenIDs.formUnion(added)
        DispatchQueue.main.asyncAfter(deadline: .now() + 8) { [weak self] in
            self?.newTokenIDs.subtract(added)
        }
        backupNudgeCheckPending = true
    }

    func addSheetDismissed() {
        guard backupNudgeCheckPending else { return }
        backupNudgeCheckPending = false
        checkBackupNudge()
    }

    func captureSnapshotBeforeAdd() {
        snapshotIDsBeforeAdd = Set(tokenStore.tokens.map(\.id))
    }

    // MARK: - Backup Nudge

    private func checkBackupNudge() {
        guard !showBackupNudge else { return }
        let count = tokenStore.tokens.count
        if settings.backupNudgeCount == 0, count >= 1 {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in
                guard let self, !self.showBackupNudge else { return }
                showBackupNudge = true
            }
        } else if settings.backupNudgeCount == 1, count >= 3 {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in
                guard let self, !self.showBackupNudge else { return }
                showBackupNudge = true
            }
        }
    }

    func handleBackupLater() {
        settings.backupNudgeCount += 1
        showBackupNudge = false
    }

    var dataActionsRequirePIN: Bool {
        KeychainManager.isPINSet()
    }

    func handleBackupExport() {
        settings.backupNudgeCount += 1
        showBackupNudge = false
        if dataActionsRequirePIN {
            showingPINAuthForBackupExport = true
        } else {
            showExportSheet = true
        }
    }

    // MARK: - Copy to Clipboard

    func copyCodeToClipboard(from token: Token) {
        let code: String
        do {
            code = try token.generateCode()
        } catch {
            ClipboardManager.shared.provideHapticFeedback(.error)
            operationErrorMessage = String(
                localized: "The code for this token couldn't be generated. Check its settings in Edit token."
            )
            return
        }
        ClipboardManager.shared.copyToClipboard(code, autoClearDelay: 30)
        ClipboardManager.shared.provideHapticFeedback(.success)
        showCopyToast = true
        announce(String(localized: "Copied"))
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
            self?.showCopyToast = false
        }
    }

    // MARK: - Token Movement (for reordering)

    func moveTokens(fromOffsets: IndexSet, toOffset: Int, in tokens: [Token]) {
        tokenStore.move(fromOffsets: fromOffsets, toOffset: toOffset, in: tokens)
    }

    // MARK: - Helper Methods

    func isTokenNew(_ token: Token) -> Bool {
        newTokenIDs.contains(token.id)
    }
}

// MARK: - TokenGroup

struct TokenGroup: Identifiable {
    let id: String
    let title: String?
    let tokens: [Token]
}
