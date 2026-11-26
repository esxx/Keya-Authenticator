import SwiftUI

struct AppLockSettingsView: View {
    @State private var viewModel: AppLockSettingsViewModel

    init(authenticationManager: AuthenticationManager, settings: AppSettings) {
        _viewModel = State(initialValue: AppLockSettingsViewModel(
            authenticationManager: authenticationManager,
            settings: settings
        ))
    }

    var body: some View {
        @Bindable var settings = viewModel.settings
        List {
            // MARK: - App Lock

            Section {
                Toggle("PIN", isOn: Binding(
                    get: { settings.isAuthenticationEnabled },
                    set: { viewModel.setAppLockEnabled($0) }
                ))
                .listRowBackground(Constants.Colors.rowBackground)

                if viewModel.canChangePIN {
                    Button("Change PIN") {
                        viewModel.changePIN()
                    }
                    .foregroundColor(.blue)
                    .listRowBackground(Constants.Colors.rowBackground)
                }
            } header: {
                Text("App lock").textCase(.uppercase)
            }

            // MARK: - Auto-lock

            if settings.isAuthenticationEnabled {
                Section {
                    Picker("Lock after", selection: $settings.lockGracePeriod) {
                        Text("Immediately").tag(0)
                        Text("5 seconds").tag(5)
                        Text("15 seconds").tag(15)
                        Text("30 seconds").tag(30)
                        Text("1 minute").tag(60)
                    }
                    .listRowBackground(Constants.Colors.rowBackground)
                } header: {
                    Text("Auto-lock").textCase(.uppercase)
                }
            }

            // MARK: - Biometric Authentication

            if viewModel.showsBiometricSection {
                Section {
                    Toggle(
                        viewModel.biometricDisplayName,
                        isOn: Binding(
                            get: { settings.useBiometricAuthentication },
                            set: { viewModel.setBiometricEnabled($0) }
                        )
                    )
                    .listRowBackground(Constants.Colors.rowBackground)
                } header: {
                    Text("Biometric authentication").textCase(.uppercase)
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(Constants.Colors.background)
        .navigationTitle("App lock")
        .navigationBarTitleDisplayMode(.inline)
        .alert("Couldn't save settings", isPresented: Binding(
            get: { viewModel.saveErrorMessage != nil },
            set: {
                if !$0 {
                    viewModel.saveErrorMessage = nil
                }
            }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(viewModel.saveErrorMessage ?? "")
        }
        .alert("Biometric unavailable", isPresented: $viewModel.showingBiometricError) {
            Button("Open Settings") {
                if let url = URL(string: UIApplication.openSettingsURLString) {
                    UIApplication.shared.open(url)
                }
            }
            Button("OK", role: .cancel) {}
        } message: {
            Text(viewModel.biometricErrorMessage ?? "")
        }
        .navigationDestination(item: $viewModel.pinSetupPresentation) { presentation in
            PINSetupSheet(mode: presentation.mode, viewModel: viewModel)
        }
    }
}
