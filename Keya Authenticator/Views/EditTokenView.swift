import SwiftUI

struct EditTokenView: View {
    @Bindable var viewModel: EditTokenViewModel
    let authenticationManager: AuthenticationManager
    let onSave: () -> Void

    @Environment(\.dismiss) private var dismiss

    @State private var secretRevealed = false
    @State private var secretCopied = false
    @State private var showingSecretCopyWarning = false
    @State private var showRevealSheet = false
    @State private var showingDiscardConfirmation = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    LabeledContent("Service") {
                        TextField("Issuer", text: $viewModel.issuer).multilineTextAlignment(.trailing)
                    }
                    .listRowBackground(Constants.Colors.rowBackground)
                    LabeledContent("Account") {
                        TextField("Name", text: $viewModel.name).multilineTextAlignment(.trailing)
                    }
                    .listRowBackground(Constants.Colors.rowBackground)
                    LabeledContent("Group") {
                        TextField("Optional group label", text: $viewModel.groupName).multilineTextAlignment(.trailing)
                    }
                    .listRowBackground(Constants.Colors.rowBackground)
                    LabeledContent("Website") {
                        TextField("example.com", text: $viewModel.website)
                            .multilineTextAlignment(.trailing)
                            .keyboardType(.URL)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                    }
                    .listRowBackground(Constants.Colors.rowBackground)
                    Toggle(isOn: $viewModel.isFavorite) {
                        Label("Favorite", systemImage: viewModel.isFavorite ? "star.fill" : "star")
                            .foregroundColor(viewModel.isFavorite ? .yellow : .primary)
                    }
                    .listRowBackground(Constants.Colors.rowBackground)
                } header: {
                    Text("Account").textCase(.uppercase)
                } footer: {
                    Text("Keya suggests this code in AutoFill on this website.")
                }

                Section {
                    LabeledContent("Type") {
                        Text(viewModel.tokenTypeDisplayName).foregroundColor(.secondary)
                    }
                    .listRowBackground(Constants.Colors.rowBackground)
                    Picker("Algorithm", selection: $viewModel.algorithm) {
                        ForEach(Algorithm.allCases, id: \.self) { Text($0.displayName).tag($0) }
                    }
                    .listRowBackground(Constants.Colors.rowBackground)
                    Picker("Digits", selection: $viewModel.digits) {
                        Text("6").tag(6)
                        Text("8").tag(8)
                    }
                    .listRowBackground(Constants.Colors.rowBackground)
                    if viewModel.originalToken.type == .totp {
                        LabeledContent("Period") {
                            TextField("30", text: $viewModel.period).keyboardType(.numberPad)
                                .multilineTextAlignment(.trailing)
                        }
                        .listRowBackground(Constants.Colors.rowBackground)
                    } else {
                        LabeledContent("Counter") {
                            TextField("0", text: $viewModel.counter).keyboardType(.numberPad)
                                .multilineTextAlignment(.trailing)
                        }
                        .listRowBackground(Constants.Colors.rowBackground)
                    }
                } header: {
                    Text("Settings").textCase(.uppercase)
                }

                Section {
                    TextEditor(text: $viewModel.notes)
                        .autocorrectionDisabled()
                        .frame(minHeight: 80)
                        .font(.body)
                        .scrollContentBackground(.hidden)
                        .listRowBackground(Constants.Colors.rowBackground)
                } header: {
                    Text("Notes").textCase(.uppercase)
                } footer: {
                    Text("Notes are stored securely in the iOS Keychain")
                }

                Section {
                    if secretRevealed {
                        Text(viewModel.secretDisplay)
                            .font(.system(.caption, design: .monospaced))
                            .foregroundColor(.secondary)
                            .accessibilityHidden(true)
                            .listRowBackground(Constants.Colors.rowBackground)
                        Button {
                            showingSecretCopyWarning = true
                        } label: {
                            Label(
                                secretCopied ? LocalizedStringKey("Copied") : LocalizedStringKey("Copy"),
                                systemImage: secretCopied ? "checkmark" : "doc.on.doc"
                            )
                        }
                        .task(id: secretCopied) {
                            guard secretCopied else { return }
                            try? await Task.sleep(for: .seconds(1.5))
                            secretCopied = false
                        }
                        .listRowBackground(Constants.Colors.rowBackground)
                        Button {
                            secretRevealed = false
                        } label: {
                            Label("Hide secret key", systemImage: "eye.slash")
                        }
                        .foregroundColor(.secondary)
                        .listRowBackground(Constants.Colors.rowBackground)
                    } else {
                        Button {
                            showRevealSheet = true
                        } label: {
                            Label("Reveal secret key", systemImage: "eye")
                        }
                        .listRowBackground(Constants.Colors.rowBackground)
                    }
                } header: {
                    Text("Secret key").textCase(.uppercase)
                } footer: {
                    if !secretRevealed {
                        Text("Your PIN is required to view the secret key")
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(Constants.Colors.background)
            .task(id: secretRevealed) {
                guard secretRevealed else { return }
                try? await Task.sleep(for: .seconds(30))
                secretRevealed = false
            }
            .navigationTitle("Edit token")
            .navigationBarTitleDisplayMode(.inline)
            .confirmingSecretCopy(isPresented: $showingSecretCopyWarning) {
                viewModel.copySecret()
                secretCopied = true
            }
            .interactiveDismissDisabled(viewModel.hasChanges)
            .background(SwipeDismissAttempt {
                if viewModel.hasChanges {
                    showingDiscardConfirmation = true
                }
            })
            .destructiveActionSheet(
                isPresented: $showingDiscardConfirmation,
                actionTitle: String(localized: "Discard changes")
            ) { dismiss() }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { save() }.fontWeight(.medium).disabled(viewModel.name.isEmpty || viewModel.isSaving)
                }
            }
            .navigationDestination(isPresented: $showRevealSheet) {
                PINPrompt(authenticationManager: authenticationManager) {
                    secretRevealed = true
                    showRevealSheet = false
                }
            }
            .alert("Duplicate token", isPresented: Binding(
                get: { viewModel.pendingDuplicateAdd != nil },
                set: {
                    if !$0 {
                        viewModel.cancelPendingDuplicateSave()
                    }
                }
            )) {
                Button("Cancel", role: .cancel) { viewModel.cancelPendingDuplicateSave() }
                Button("Save anyway") { confirmDuplicateSave() }
            } message: {
                if let name = viewModel.pendingDuplicateAdd?.existingName {
                    Text("This matches the secret already saved as \(name). Save it anyway?")
                } else {
                    Text("This token's secret is already in your vault. Save it anyway?")
                }
            }
            .alert("Something went wrong", isPresented: Binding(
                get: { viewModel.errorMessage != nil },
                set: {
                    if !$0 {
                        viewModel.errorMessage = nil
                    }
                }
            )) {
                Button("OK", role: .cancel) { viewModel.errorMessage = nil }
            } message: {
                Text(viewModel.errorMessage ?? "")
            }
        }
    }

    private func save() {
        Task {
            let success = await viewModel.saveToken()
            if success {
                await MainActor.run {
                    onSave()
                    dismiss()
                }
            }
        }
    }

    private func confirmDuplicateSave() {
        Task {
            let success = await viewModel.confirmPendingDuplicateSave()
            if success {
                await MainActor.run {
                    onSave()
                    dismiss()
                }
            }
        }
    }
}
