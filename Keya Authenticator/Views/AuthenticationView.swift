import SwiftUI

struct AuthenticationView: View {
    @State private var viewModel: AuthenticationViewModel
    let onUnlock: () -> Void

    @State private var pinFocused = false
    @State private var contentOpacity: Double
    @State private var showBiometricChangedAlert = false
    @State private var biometricPromptPending = false
    @Environment(\.scenePhase) private var scenePhase

    init(
        authenticationManager: AuthenticationManager,
        settings: AppSettings,
        onUnlock: @escaping () -> Void,
        onResetRequested: @escaping () throws -> Void
    ) {
        let viewModel = AuthenticationViewModel(authenticationManager: authenticationManager, settings: settings)
        viewModel.onUnlock = onUnlock
        viewModel.onResetRequested = onResetRequested
        _viewModel = State(initialValue: viewModel)
        self.onUnlock = onUnlock

        let willTrigger = settings.useBiometricAuthentication
            && settings.biometricActivated
            && viewModel.biometricAvailable
        _contentOpacity = State(initialValue: willTrigger ? 0 : 1)
    }

    private var willAutoTriggerBiometric: Bool {
        viewModel.settings.useBiometricAuthentication
            && viewModel.settings.biometricActivated
            && viewModel.biometricAvailable
    }

    var body: some View {
        VStack(spacing: 0) {
            Spacer()
            Image("AppIconImage").resizable().scaledToFit()
                .frame(width: 64, height: 64)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                .padding(.bottom, 20)
                .accessibilityHidden(true)

            Text("app.name").font(.title2.weight(.medium)).padding(.bottom, 4)
                .accessibilityAddTraits(.isHeader)
            Text(String(localized: "Enter PIN to unlock")).font(.subheadline).foregroundColor(.secondary).padding(
                .bottom,
                32
            )
            .accessibilityAddTraits(.isHeader)

            PINEntryView(
                pin: $viewModel.pinText,
                isFocused: $pinFocused,
                prompt: String(localized: "Enter PIN to unlock"),
                errorMessage: viewModel.errorMessage,
                shakeTrigger: viewModel.pinAttempt.failureCount,
                onComplete: { viewModel.authenticateWithPIN() }
            )

            Button("Forgot PIN?") { viewModel.showingForgotPINConfirmation = true }
                .font(.footnote)
                .padding(.top, 16)

            Spacer()

            if viewModel.settings.useBiometricAuthentication,
               viewModel.settings.biometricActivated,
               viewModel.biometricAvailable
            {
                Button { authenticateWithBiometrics() } label: {
                    HStack(spacing: 8) {
                        Image(systemName: viewModel.biometricIcon)
                        Text(String(localized: "Unlock with \(viewModel.biometricDisplayName)"))
                    }
                    .font(.subheadline.weight(.medium)).foregroundColor(.blue)
                }
                .padding(.bottom, 24)
                .accessibilityLabel(String(localized: "Unlock with \(viewModel.biometricDisplayName)"))
            } else {
                Spacer().frame(height: 24)
            }
        }
        .opacity(contentOpacity)
        .contentShape(Rectangle())
        .onTapGesture { pinFocused = true }
        .onAppear {
            viewModel.pinAttempt.showLockoutIfActive()
            if willAutoTriggerBiometric {
                contentOpacity = 0
                if scenePhase == .active {
                    authenticateWithBiometrics()
                } else {
                    biometricPromptPending = true
                }
            } else {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { pinFocused = true }
            }
        }
        .onChange(of: scenePhase) { _, phase in
            guard phase == .active, biometricPromptPending else { return }
            biometricPromptPending = false
            authenticateWithBiometrics()
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(String(localized: "PIN unlock screen"))
        .alert(viewModel.biometricChangeNotice.title, isPresented: $showBiometricChangedAlert) {
            Button("OK", role: .cancel) { onUnlock() }
        } message: {
            Text(viewModel.biometricChangeNotice.message)
        }
        .alert("Erase Keya's data?", isPresented: $viewModel.showingForgotPINConfirmation) {
            Button("Erase", role: .destructive) {
                Task { await viewModel.eraseAfterForgottenPIN() }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(
                "Without your PIN, the only way back into Keya is to erase all of its data, including every token. Your iPhone passcode confirms it's you. If you have a backup, you can import it after you set a new PIN."
            )
        }
        .alert("Couldn't erase Keya's data", isPresented: Binding(
            get: { viewModel.forgotPINMessage != nil },
            set: {
                if !$0 {
                    viewModel.forgotPINMessage = nil
                }
            }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(viewModel.forgotPINMessage ?? "")
        }
        .onChange(of: viewModel.biometricChangedDetected) { _, detected in
            guard detected else { return }
            showBiometricChangedAlert = true
        }
    }

    private func authenticateWithBiometrics() {
        Task {
            await viewModel.authenticateWithBiometrics()
            await MainActor.run {
                if viewModel.errorMessage != nil {
                    withAnimation(.easeIn(duration: 0.2)) { contentOpacity = 1 }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { pinFocused = true }
                }
            }
        }
    }
}
