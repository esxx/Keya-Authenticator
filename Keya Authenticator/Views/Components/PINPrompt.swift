import SwiftUI

struct PINPrompt: View {
    let onSuccess: () -> Void

    @Environment(\.eraseKeyaData) private var eraseKeyaData
    @State private var forgottenPIN = ForgottenPINReset()
    @State private var attempt: PINAttempt
    @State private var pinText = ""
    @State private var pinFocused = false

    init(authenticationManager: AuthenticationManager, onSuccess: @escaping () -> Void) {
        _attempt = State(initialValue: PINAttempt(authenticationManager: authenticationManager))
        self.onSuccess = onSuccess
    }

    var body: some View {
        VStack(spacing: 0) {
            Spacer()

            Image("AppIconImage")
                .resizable()
                .scaledToFit()
                .frame(width: 64, height: 64)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                .padding(.bottom, 20)
                .accessibilityHidden(true)

            Text("app.name")
                .font(.title2.weight(.medium))
                .padding(.bottom, 4)
                .accessibilityAddTraits(.isHeader)

            Text("Enter PIN to unlock")
                .font(.subheadline)
                .foregroundColor(.secondary)
                .padding(.bottom, 32)
                .accessibilityAddTraits(.isHeader)

            PINEntryView(
                pin: $pinText,
                isFocused: $pinFocused,
                prompt: String(localized: "Enter PIN to unlock"),
                errorMessage: attempt.message,
                shakeTrigger: attempt.failureCount,
                onComplete: verify
            )

            if eraseKeyaData != nil {
                Button("Forgot PIN?") { forgottenPIN.showingConfirmation = true }
                    .font(.footnote)
                    .padding(.top, 16)
            }

            Spacer()

            Spacer().frame(height: 24)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Constants.Colors.background.ignoresSafeArea())
        .contentShape(Rectangle())
        .onTapGesture { pinFocused = true }
        .forgotPINAlerts(
            forgottenPIN,
            message: Text(
                "The only way to set a new PIN is to erase all of Keya's data, including every token and setting. This can't be undone, and you'll need to add your accounts again. Your iPhone confirms it's you first. If you have a backup, you can import it after you set a new PIN."
            )
        )
        .onAppear {
            forgottenPIN.onResetRequested = eraseKeyaData
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { pinFocused = true }
            attempt.showLockoutIfActive()
        }
    }

    private func verify() {
        guard attempt.submit(pinText) != nil else {
            pinText = ""
            return
        }
        onSuccess()
    }
}
