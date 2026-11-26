import SwiftUI

struct PINSetupSheet: View {
    let mode: AppLockSettingsViewModel.PINSetupMode
    @Bindable var viewModel: AppLockSettingsViewModel

    var body: some View {
        Form {
            Section {
                SecureField("New PIN", text: $viewModel.newPIN)
                    .keyboardType(.numberPad)
                SecureField("Confirm PIN", text: $viewModel.confirmPIN)
                    .keyboardType(.numberPad)

                if !viewModel.newPIN.isEmpty, !viewModel.confirmPIN.isEmpty, viewModel.newPIN != viewModel.confirmPIN {
                    Text("PINs don't match")
                        .font(.caption)
                        .foregroundColor(.red)
                }
                if !viewModel.newPIN.isEmpty, viewModel.newPINIsInvalid {
                    Text("PIN must be 6 digits")
                        .font(.caption)
                        .foregroundColor(.orange)
                }
            } header: {
                Text(mode == .changeExisting ? "Change PIN" : "Set PIN").textCase(.uppercase)
            } footer: {
                Text(
                    "Choose any 6 digits just for Keya. This isn't your iPhone passcode. Remember this PIN: if you forget it, the only way back in is to erase Keya's data."
                )
            }

            if let errorMessage = viewModel.pinErrorMessage {
                Section {
                    Text(errorMessage)
                        .foregroundColor(.red)
                        .font(.caption)
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(Constants.Colors.background)
        .navigationTitle(mode == .changeExisting ? "Change PIN" : "Set PIN")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Save") { viewModel.savePIN(mode: mode) }
                    .disabled(viewModel.isSaveDisabled)
            }
        }
    }
}
