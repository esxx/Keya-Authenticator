import Foundation
import LocalAuthentication
import SwiftUI

@Observable
final class AuthenticationViewModel {
    nonisolated deinit {}

    // MARK: - Dependencies

    let authenticationManager: AuthenticationManager
    let settings: AppSettings
    let pinAttempt: PINAttempt

    // MARK: - Forgotten PIN

    var showingForgotPINConfirmation = false
    var forgotPINMessage: String?
    var onResetRequested: (() throws -> Void)?
    @ObservationIgnored var confirmDeviceOwner: (String) async -> LAError? = { reason in
        do {
            try await LAContext().evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason)
            return nil
        } catch let error as LAError {
            return error
        } catch {
            return LAError(.authenticationFailed)
        }
    }

    func eraseAfterForgottenPIN() async {
        let error = await confirmDeviceOwner(String(localized: "Confirm it's you to erase Keya's data"))
        guard let error else {
            do {
                try onResetRequested?()
            } catch {
                forgotPINMessage = error.localizedDescription
            }
            return
        }
        if error.code == .passcodeNotSet {
            forgotPINMessage = String(
                localized: "Set a passcode for your iPhone first. Keya erases its data only after your iPhone passcode confirms it's you."
            )
        }
    }

    // MARK: - Published Properties

    var pinText = ""
    var biometricAvailable = false
    var biometricIcon = "faceid"
    var biometricDisplayName = String(localized: "Face ID")

    var errorMessage: String? {
        pinAttempt.message ?? otherMessage
    }

    private var otherMessage: String?

    // MARK: - Callbacks

    var onUnlock: (() -> Void)?
    var biometricChangedDetected = false
    var biometricChangeNotice = BiometricChangeNotice.changed

    // MARK: - Initialization

    init(authenticationManager: AuthenticationManager, settings: AppSettings) {
        self.authenticationManager = authenticationManager
        self.settings = settings
        pinAttempt = PINAttempt(authenticationManager: authenticationManager)
        updateBiometricStatus()
    }

    // MARK: - Biometric Status

    private func updateBiometricStatus() {
        biometricAvailable = authenticationManager.isBiometricAvailable
        biometricIcon = authenticationManager.biometricIcon
        biometricDisplayName = authenticationManager.biometricDisplayName
    }

    // MARK: - PIN Authentication

    func authenticateWithPIN() {
        guard !pinText.isEmpty else {
            otherMessage = String(localized: "Please enter your PIN")
            return
        }
        otherMessage = nil

        let result = pinAttempt.submit(pinText)
        pinText = ""
        guard let result else {
            ClipboardManager.shared.provideHapticFeedback(.error)
            return
        }
        ClipboardManager.shared.provideHapticFeedback(.success)
        if result == .successBiometricChanged {
            biometricChangeNotice = BiometricChangeNotice(
                biometricsAvailable: authenticationManager.isBiometricAvailable,
                usesFaceID: authenticationManager.usesFaceID
            )
            settings.useBiometricAuthentication = false
            settings.biometricActivated = false
            authenticationManager.clearBiometricFingerprint()
            biometricChangedDetected = true
            return
        }
        onUnlock?()
    }

    // MARK: - Biometric Authentication

    func authenticateWithBiometrics() async {
        guard biometricAvailable else {
            otherMessage = String(localized: "Biometric unavailable")
            return
        }

        otherMessage = nil
        if pinAttempt.lockoutSecondsRemaining == nil {
            pinAttempt.clearMessage()
        }

        do {
            try await authenticationManager.authenticateWithBiometrics()
            await MainActor.run {
                onUnlock?()
            }
        } catch let error as AuthenticationManager.AuthenticationError {
            await MainActor.run {
                otherMessage = error.localizedDescription
                updateBiometricStatus()
            }
        } catch {
            await MainActor.run {
                otherMessage = String(localized: "Authentication failed")
            }
        }
    }
}
