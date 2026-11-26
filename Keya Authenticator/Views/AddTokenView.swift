import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

// MARK: - Add Token View (2FAS-style: live scanner + other methods)

struct AddTokenView: View {
    @ScaledMetric(relativeTo: .body) private var optionIconColumn: CGFloat = 52
    @ScaledMetric(relativeTo: .caption) private var chevronSize: CGFloat = 12
    @Bindable var viewModel: AddTokenViewModel
    let onTokenAdded: () -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var showManual = false
    @State private var showGallery = false
    @State private var showFiles = false
    @State private var selectedPhoto: PhotosPickerItem? = nil
    @State private var showingDiscardConfirmation = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 0) {
                    Color.clear
                        .aspectRatio(1, contentMode: .fit)
                        .overlay {
                            QRScannerView(onResult: { result in
                                if case let .success(qr) = result {
                                    viewModel.handleScannedQR(qr)
                                } else if case let .failure(err) = result {
                                    viewModel.errorMessage = err.localizedDescription
                                }
                            }, isActive: !(showManual || showGallery || showFiles || viewModel.isShowingAlert))
                        }
                        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                .stroke(Color.primary.opacity(0.08), lineWidth: 1)
                        )
                        .accessibilityElement(children: .contain)
                        .accessibilityIdentifier("qrScanner")
                        .padding(.horizontal, 16)

                    if let err = viewModel.errorMessage {
                        Text(err)
                            .font(.caption)
                            .foregroundColor(.red)
                            .padding(.horizontal, 16)
                            .padding(.top, 8)
                            .transition(.opacity)
                    }

                    VStack(alignment: .leading, spacing: 0) {
                        Text("Other methods?")
                            .font(.headline)
                            .padding(.horizontal, 16)
                            .padding(.top, 24)
                            .padding(.bottom, 8)

                        VStack(spacing: 0) {
                            methodRow(
                                icon: "folder.fill",
                                title: "Import from Files",
                                subtitle: "JSON from Aegis, 2FAS, Raivo, LastPass or Keya Authenticator"
                            ) {
                                showFiles = true
                            }
                            Divider().padding(.leading, optionIconColumn)
                            methodRow(
                                icon: "photo.on.rectangle.fill",
                                title: "Import from Photo Library",
                                subtitle: "QR code screenshots"
                            ) { showGallery = true }
                            Divider().padding(.leading, optionIconColumn)
                            methodRow(
                                icon: "keyboard.fill",
                                title: "Enter the secret key manually"
                            ) { showManual = true }
                        }
                        .background(Constants.Colors.rowBackground)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .padding(.horizontal, 16)
                    }

                    Spacer()
                }
            }
            .background(Constants.Colors.background.ignoresSafeArea())
            .animation(.easeInOut(duration: 0.2), value: viewModel.errorMessage)
            .navigationTitle("Add tokens")
            .navigationBarTitleDisplayMode(.inline)
            .interactiveDismissDisabled(viewModel.hasManualInput)
            .background(SwipeDismissAttempt {
                if viewModel.hasManualInput {
                    showingDiscardConfirmation = true
                }
            })
            .destructiveActionSheet(
                isPresented: $showingDiscardConfirmation,
                actionTitle: String(localized: "Discard changes")
            ) { dismiss() }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    CloseButton { dismiss() }
                }
            }
            .navigationDestination(isPresented: $showManual) {
                ManualTokenEntryView(viewModel: viewModel) {
                    if viewModel.hasManualInput {
                        showingDiscardConfirmation = true
                    }
                }
            }
            .onChange(of: viewModel.prefillCount, initial: true) { _, count in
                if count > 0 {
                    showManual = true
                }
            }
            .photosPicker(isPresented: $showGallery, selection: $selectedPhoto, matching: .images)
            .onChange(of: selectedPhoto) { _, newItem in
                guard let item = newItem else { return }
                Task { await viewModel.importGalleryPhoto(item)
                    selectedPhoto = nil
                }
            }
            .fileImporter(
                isPresented: $showFiles,
                allowedContentTypes: [.json, .plainText] + [UTType(filenameExtension: "2fas")].compactMap { $0 },
                allowsMultipleSelection: false
            ) { result in
                viewModel.handleFileImport(result)
            }
            .navigationDestination(isPresented: $viewModel.showEncryptedImportSheet) {
                if let encData = viewModel.pendingEncryptedData {
                    EncryptedImportPasswordSheet(
                        decrypt: { password in try await viewModel.decryptImport(encData, password: password) },
                        onComplete: { result in viewModel.handleEncryptedImportResult(result) }
                    )
                }
            }
            .onChange(of: viewModel.showEncryptedImportSheet) { _, isShowing in
                if !isShowing, viewModel.pendingEncryptedData != nil {
                    viewModel.handleEncryptedImportResult(nil)
                }
            }
            .onAppear { viewModel.onTokenAdded = onTokenAdded }
            .onDisappear { viewModel.cancelPendingImport() }
            .onChange(of: viewModel.shouldDismiss) { _, shouldDismiss in
                if shouldDismiss {
                    viewModel.shouldDismiss = false
                    dismiss()
                }
            }
            .alert("Some tokens skipped", isPresented: .init(
                get: { viewModel.importSkippedCount > 0 || viewModel.importAlreadyInVaultCount > 0 },
                set: {
                    if !$0 {
                        viewModel.acknowledgeImportSummary()
                    }
                }
            )) {
                Button("OK", role: .cancel) { viewModel.acknowledgeImportSummary() }
            } message: {
                Text(viewModel.importSummary)
            }
            .alert("Duplicate token", isPresented: Binding(
                get: { viewModel.pendingDuplicateAdd != nil },
                set: {
                    if !$0 {
                        viewModel.cancelPendingDuplicateAdd()
                    }
                }
            )) {
                Button("Cancel", role: .cancel) { viewModel.cancelPendingDuplicateAdd() }
                Button("Add anyway") { viewModel.confirmPendingDuplicateAdd() }
            } message: {
                if let names = viewModel.pendingDuplicateAdd?.existingNames, !names.isEmpty {
                    Text("This matches the secret already saved as \(names.joined(separator: ", ")). Add it anyway?")
                } else {
                    Text("This token's secret is already in your vault. Add it anyway?")
                }
            }
        }
    }

    // MARK: - Method row

    private func methodRow(
        icon: String,
        title: LocalizedStringKey,
        subtitle: LocalizedStringKey? = nil,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 0) {
                Image(systemName: icon)
                    .font(.system(size: optionIconColumn * 15 / 52, weight: .medium))
                    .foregroundColor(.blue)
                    .frame(width: optionIconColumn, alignment: .center)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.body)
                        .foregroundColor(.primary)
                    if let subtitle {
                        Text(subtitle)
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.system(size: chevronSize, weight: .semibold))
                    .foregroundColor(Color(.tertiaryLabel))
                    .padding(.trailing, 16)
            }
            .padding(.vertical, 14)
        }
        .buttonStyle(.plain)
    }
}

#Preview {
    AddTokenView(
        viewModel: AddTokenViewModel(
            tokenStore: TokenStore(),
            settings: AppSettings()
        ),
        onTokenAdded: {}
    )
}
