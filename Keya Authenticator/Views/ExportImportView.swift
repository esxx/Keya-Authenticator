import Accessibility
import PhotosUI
import StoreKit
import SwiftUI
import UniformTypeIdentifiers

// MARK: - ExportDocument

struct ExportDocument: FileDocument {
    static var readableContentTypes: [UTType] = [.json, .plainText]

    var data: Data?

    init(data: Data?) {
        self.data = data
    }

    init(configuration: ReadConfiguration) throws {
        data = configuration.file.regularFileContents
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data ?? Data())
    }
}

// MARK: - TokenTransferView

struct TokenTransferView: View {
    @ScaledMetric(relativeTo: .subheadline) private var noteIconColumn: CGFloat = 20
    @Environment(\.requestReview) private var requestReview
    @Bindable var viewModel: ExportImportViewModel
    @State private var showPlaintextConfirm = false

    var body: some View {
        Form {
            exportSection
            notesSection
        }
        .scrollContentBackground(.hidden)
        .background(Constants.Colors.background)
        .navigationTitle("Export (backup)")
        .navigationBarTitleDisplayMode(.inline)
        .fileExporter(
            isPresented: $viewModel.showExportPicker,
            document: ExportDocument(data: viewModel.exportData),
            contentType: .json,
            defaultFilename: viewModel.exportFilename.isEmpty ? viewModel.defaultExportFilename : viewModel
                .exportFilename
        ) { viewModel.handleExportResult($0) }
        .navigationDestination(isPresented: $viewModel.showEncryptedExportSheet) {
            EncryptedExportPasswordSheet(encrypt: viewModel.encryptedVault(password:)) { data in
                viewModel.exportFilename = viewModel.defaultEncryptedExportFilename
                viewModel.exportData = data
                viewModel.showEncryptedExportSheet = false
                viewModel.showExportPicker = true
            }
        }
        .navigationDestination(isPresented: $viewModel.showMigrationQR) {
            MigrationQRExportView(tokenStore: viewModel.tokenStore)
        }
        .alert("Export successful", isPresented: $viewModel.showExportSuccess) {
            Button("OK", role: .cancel) {
                viewModel.exportData = nil
                requestReviewAfterExport()
            }
        } message: {
            Text("Your tokens have been saved to a JSON file")
        }
    }

    private func requestReviewAfterExport() {
        let settings = viewModel.settings
        guard ReviewPrompt.shouldRequest(
            activeDays: settings.activeDayCount,
            tokenCount: viewModel.tokenStore.tokens.count,
            currentVersion: Constants.appVersion,
            lastPromptedVersion: settings.lastReviewPromptVersion
        ) else { return }
        settings.lastReviewPromptVersion = Constants.appVersion
        Task {
            guard await (try? Task.sleep(for: .seconds(2))) != nil else { return }
            requestReview()
        }
    }

    // MARK: - Export Section

    private var exportSection: some View {
        Section {
            Button {
                showPlaintextConfirm = true
            } label: {
                if viewModel.isExporting {
                    HStack { ProgressView().scaleEffect(0.8)
                        Text("Exporting…")
                    }
                } else {
                    Label("Export as JSON", systemImage: "doc.text")
                }
            }
            .disabled(viewModel.isExporting || !viewModel.hasTokens)
            .foregroundColor(viewModel.isExporting || !viewModel.hasTokens ? .gray : .blue)
            .listRowBackground(Constants.Colors.rowBackground)
            .alert("Unencrypted export", isPresented: $showPlaintextConfirm) {
                Button("Export", role: .destructive) {
                    viewModel.exportFilename = viewModel.defaultExportFilename
                    viewModel.startJSONExport()
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text(
                    "This backup will contain your token secrets in plain text. Store it in a secure location such as an encrypted disk or password manager. Consider using encrypted JSON instead."
                )
            }

            Button {
                viewModel.showEncryptedExportSheet = true
            } label: {
                Label("Export as encrypted JSON", systemImage: "lock.doc")
            }
            .disabled(!viewModel.hasTokens)
            .foregroundColor(viewModel.hasTokens ? .blue : .gray)
            .listRowBackground(Constants.Colors.rowBackground)

            Button {
                viewModel.showMigrationQR = true
            } label: {
                Label("Export as QR code", systemImage: "qrcode")
            }
            .disabled(!viewModel.hasTokens)
            .foregroundColor(viewModel.hasTokens ? .blue : .gray)
            .listRowBackground(Constants.Colors.rowBackground)

            if let err = viewModel.exportError {
                Text(err).font(.caption).foregroundColor(.red)
            }

            if viewModel.unreadableTokenCount > 0 {
                Text(
                    "Some tokens couldn't be read and won't be included in this backup (\(viewModel.unreadableTokenCount))."
                )
                .font(.caption).foregroundColor(.orange)
                .listRowBackground(Constants.Colors.rowBackground)
            }
        } header: {
            Text("Export").textCase(.uppercase)
        } footer: {
            if !viewModel.hasTokens {
                Text("Add some tokens first before exporting a backup")
            }
        }
    }

    // MARK: - Notes Section

    private var notesSection: some View {
        Section {
            noteRow(
                icon: "lock.open.fill",
                color: .orange,
                title: "Plaintext JSON is unencrypted",
                detail: "Store in a secure location such as an encrypted disk or password manager"
            )
            .listRowBackground(Constants.Colors.rowBackground)
            noteRow(
                icon: "lock.fill",
                color: .green,
                title: "Encrypted JSON is recommended",
                detail: "AES-256-GCM with PBKDF2. Export requires a password, so keep it somewhere safe."
            )
            .listRowBackground(Constants.Colors.rowBackground)
            noteRow(
                icon: "arrow.triangle.2.circlepath",
                color: .blue,
                title: "QR code export uses Google Authenticator format",
                detail: "otpauth-migration:// (compatible with Google Authenticator, Aegis, 2FAS, Raivo...)"
            )
            .listRowBackground(Constants.Colors.rowBackground)
        } header: { Text("Good to know").textCase(.uppercase) }
    }

    private func noteRow(
        icon: String,
        color: Color,
        title: LocalizedStringKey,
        detail: LocalizedStringKey
    ) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: noteIconColumn * 14 / 20))
                .foregroundColor(color)
                .frame(width: noteIconColumn, alignment: .center)
                .padding(.top, 1)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.caption.weight(.medium))
                Text(detail).font(.caption2).foregroundColor(.secondary)
            }
        }
        .padding(.vertical, 2)
    }
}

// MARK: - Migration QR Export View

struct MigrationQRExportView: View {
    @State private var viewModel: MigrationQRExportViewModel
    @State private var currentPage = 0
    @State private var imagePendingShare: UIImage?

    init(tokenStore: TokenStore) {
        _viewModel = State(initialValue: MigrationQRExportViewModel(tokenStore: tokenStore))
    }

    var body: some View {
        Group {
            if viewModel.isLoading {
                ProgressView("Generating QR codes…")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let errorMessage = viewModel.errorMessage {
                ContentUnavailableView(
                    "Cannot export",
                    systemImage: "exclamationmark.triangle",
                    description: Text(errorMessage)
                )
            } else {
                qrCarousel
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Constants.Colors.background)
        .navigationTitle("Export as QR code")
        .navigationBarTitleDisplayMode(.inline)
        .task { viewModel.generate() }
        .confirmingSecretShare($imagePendingShare)
    }

    private var qrCarousel: some View {
        VStack(spacing: 0) {
            if viewModel.qrImages.count > 1 {
                Text("QR code \(currentPage + 1) of \(viewModel.qrImages.count)")
                    .font(.subheadline)
                    .foregroundColor(.secondary)
                    .padding(.top, 16)
            }

            TabView(selection: $currentPage) {
                ForEach(Array(viewModel.qrImages.enumerated()), id: \.offset) { index, img in
                    VStack(spacing: 20) {
                        Image(uiImage: img)
                            .interpolation(.none)
                            .resizable()
                            .scaledToFit()
                            .frame(width: 280, height: 280)
                            .padding(20)
                            .background(Color.white)
                            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))

                        Button {
                            imagePendingShare = img
                        } label: {
                            Label(
                                "Share QR code",
                                systemImage: "square.and.arrow.up"
                            )
                            .font(.body.weight(.medium))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                            .background(Color.blue)
                            .foregroundColor(.white)
                            .clipShape(RoundedRectangle(cornerRadius: 12))
                        }
                        .padding(.horizontal, 32)
                    }
                    .tag(index)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: viewModel.qrImages.count > 1 ? .always : .never))

            Text("Scan this QR code with any compatible app")
                .font(.caption)
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 32)
                .padding(.bottom, viewModel.excludedCount > 0 ? 8 : 24)

            if viewModel.excludedCount > 0 {
                Text(viewModel.excludedNote)
                    .font(.caption)
                    .foregroundColor(.orange)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 32)
                    .padding(.bottom, 24)
            }
        }
    }
}

// MARK: - Encrypted Export Password Sheet

struct EncryptedExportPasswordSheet: View {
    let encrypt: (String) async throws -> Data
    let onComplete: (Data) -> Void

    @State private var password = ""
    @State private var confirmPassword = ""
    @State private var isExporting = false
    @State private var work: Task<Void, Never>?
    @State private var errorMessage: String? = nil

    private var passwordsMatch: Bool {
        password == confirmPassword
    }

    private var canExport: Bool {
        password.count >= 8 && passwordsMatch && !isExporting
    }

    var body: some View {
        Form {
            Section {
                SecureField("Password", text: $password)
                    .listRowBackground(Constants.Colors.rowBackground)
                SecureField("Confirm password", text: $confirmPassword)
                    .listRowBackground(Constants.Colors.rowBackground)
                if !password.isEmpty, !confirmPassword.isEmpty, !passwordsMatch {
                    Text("Passwords don't match").font(.caption).foregroundColor(.red)
                        .listRowBackground(Constants.Colors.rowBackground)
                }
                if let err = errorMessage {
                    Text(err).font(.caption).foregroundColor(.red)
                        .listRowBackground(Constants.Colors.rowBackground)
                }
            } header: {
                Text("Set password").textCase(.uppercase)
            } footer: {
                Text(
                    "Your tokens will be encrypted with AES-256-GCM. You'll need this password to import the backup."
                )
            }
        }
        .scrollContentBackground(.hidden)
        .background(Constants.Colors.background)
        .navigationTitle("Export as encrypted JSON")
        .navigationBarTitleDisplayMode(.inline)
        .onDisappear { work?.cancel() }
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                if isExporting {
                    ProgressView().accessibilityLabel("Encrypting…")
                } else {
                    Button("Export") { doExport() }.disabled(!canExport)
                }
            }
        }
    }

    private func doExport() {
        isExporting = true
        errorMessage = nil
        let password = password
        work?.cancel()
        work = Task {
            do {
                let data = try await encrypt(password)
                guard !Task.isCancelled else { return }
                onComplete(data)
            } catch {
                guard !Task.isCancelled else { return }
                isExporting = false
                errorMessage = error.localizedDescription
                AccessibilityNotification.Announcement(error.localizedDescription).post()
            }
        }
    }
}

// MARK: - Encrypted Import Password Sheet

struct EncryptedImportPasswordSheet: View {
    let decrypt: (String) async throws -> ExportImportManager.ImportResult
    let onComplete: (ExportImportManager.ImportResult?) -> Void

    @State private var password = ""
    @State private var isDecrypting = false
    @State private var work: Task<Void, Never>?
    @State private var errorMessage: String? = nil

    var body: some View {
        Form {
            Section {
                SecureField("Password", text: $password)
                    .listRowBackground(Constants.Colors.rowBackground)
                if let err = errorMessage {
                    Text(err).font(.caption).foregroundColor(.red)
                        .listRowBackground(Constants.Colors.rowBackground)
                }
            } header: {
                Text("Enter the password for this backup").textCase(.uppercase)
            } footer: {
                Text("The backup is encrypted with AES-256-GCM. Enter the password used when it was exported.")
            }
        }
        .scrollContentBackground(.hidden)
        .background(Constants.Colors.background)
        .navigationTitle("Encrypted JSON import")
        .navigationBarTitleDisplayMode(.inline)
        .onDisappear { work?.cancel() }
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                if isDecrypting {
                    ProgressView().accessibilityLabel("Decrypting…")
                } else {
                    Button("Import") { doImport() }.disabled(password.isEmpty)
                }
            }
        }
    }

    private func doImport() {
        isDecrypting = true
        errorMessage = nil
        let enteredPassword = password
        work?.cancel()
        work = Task {
            do {
                let result = try await decrypt(enteredPassword)
                guard !Task.isCancelled else { return }
                onComplete(result)
            } catch is CancellationError {
                return
            } catch ExportImportError.wrongPassword {
                isDecrypting = false
                errorMessage = ExportImportError.wrongPassword.localizedDescription
                AccessibilityNotification.Announcement(ExportImportError.wrongPassword.localizedDescription).post()
                password = ""
            } catch {
                guard !Task.isCancelled else { return }
                isDecrypting = false
                errorMessage = error.localizedDescription
                AccessibilityNotification.Announcement(error.localizedDescription).post()
            }
        }
    }
}

// MARK: - Preview

#Preview {
    NavigationStack {
        TokenTransferView(viewModel: ExportImportViewModel(tokenStore: TokenStore(), settings: AppSettings()))
    }
}
