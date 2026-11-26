import Accessibility
import LocalAuthentication
import SwiftUI

@Observable
final class AppLockSettingsViewModel {
    nonisolated deinit {}

    enum PINSetupMode { case setNew, changeExisting }

    struct PINSetupPresentation: Identifiable, Hashable {
        let id = UUID()
        let mode: PINSetupMode
    }

    let authenticationManager: AuthenticationManager
    let settings: AppSettings

    var pinSetupPresentation: PINSetupPresentation? {
        didSet {
            if pinSetupPresentation == nil {
                newPIN = ""
                confirmPIN = ""
                pinErrorMessage = nil
            }
        }
    }

    var newPIN = ""
    var confirmPIN = ""
    var pinErrorMessage: String?
    var biometricErrorMessage: String?
    var showingBiometricError = false

    init(authenticationManager: AuthenticationManager, settings: AppSettings) {
        self.authenticationManager = authenticationManager
        self.settings = settings
    }

    // MARK: - State

    var canChangePIN: Bool {
        settings.isAuthenticationEnabled && KeychainManager.isPINSet()
    }

    var showsBiometricSection: Bool {
        settings.isAuthenticationEnabled && authenticationManager.isBiometricAvailable
    }

    var biometricDisplayName: String {
        authenticationManager.biometricDisplayName
    }

    // MARK: - App lock

    func setAppLockEnabled(_ enabled: Bool) {
        guard enabled else {
            settings.isAuthenticationEnabled = false
            return
        }
        if KeychainManager.isPINSet() {
            settings.isAuthenticationEnabled = true
        } else {
            pinSetupPresentation = PINSetupPresentation(mode: .setNew)
        }
    }

    func changePIN() {
        pinSetupPresentation = PINSetupPresentation(mode: .changeExisting)
    }

    // MARK: - PIN setup

    var newPINIsInvalid: Bool {
        newPIN.count != AuthenticationManager.pinLength || !newPIN.allSatisfy(\.isNumber)
    }

    var isSaveDisabled: Bool {
        newPIN.isEmpty || confirmPIN.isEmpty || newPIN != confirmPIN || newPINIsInvalid
    }

    func savePIN(mode: PINSetupMode) {
        guard !isSaveDisabled else { return }
        do {
            let biometricChanged = mode == .changeExisting && authenticationManager.hasBiometricFingerprintChanged
            try authenticationManager.setPIN(newPIN, confirmPin: confirmPIN, allowOverwrite: mode == .changeExisting)
            if mode == .setNew {
                settings.isAuthenticationEnabled = true
            }
            if biometricChanged {
                settings.useBiometricAuthentication = false
                settings.biometricActivated = false
                authenticationManager.clearBiometricFingerprint()
            }
            pinSetupPresentation = nil
        } catch {
            pinErrorMessage = error.localizedDescription
            AccessibilityNotification.Announcement(error.localizedDescription).post()
        }
    }

    // MARK: - Biometrics

    func setBiometricEnabled(_ enabled: Bool) {
        guard enabled else {
            settings.useBiometricAuthentication = false
            settings.biometricActivated = false
            return
        }
        var error: NSError?
        let context = LAContext()
        guard context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &error) else {
            settings.useBiometricAuthentication = false
            biometricErrorMessage = unavailableMessage(for: error as? LAError)
            showingBiometricError = true
            return
        }
        let name = biometricDisplayName
        Task {
            do {
                try await context.evaluatePolicy(
                    .deviceOwnerAuthenticationWithBiometrics,
                    localizedReason: String(localized: "Confirm to enable \(name) unlock")
                )
                settings.useBiometricAuthentication = true
                settings.biometricActivated = true
                authenticationManager.updateBiometricFingerprint()
            } catch {
                settings.useBiometricAuthentication = false
                settings.biometricActivated = false
            }
        }
    }

    private func unavailableMessage(for error: LAError?) -> String {
        let name = biometricDisplayName
        switch error?.code {
        case .biometryNotAvailable:
            return String(
                localized: "\(Constants.appName) doesn't have permission to use \(name). Tap 'Open Settings' to allow it."
            )
        case .biometryNotEnrolled:
            return String(
                localized: "\(name) is not set up on this device. Go to iOS Settings → \(name) & Passcode to enroll."
            )
        case .passcodeNotSet:
            return String(
                localized: "A device passcode is required to use \(name). Set one in iOS Settings → \(name) & Passcode."
            )
        default:
            return String(localized: "\(name) is not available right now.")
        }
    }

    // MARK: - Save errors

    var saveErrorMessage: String? {
        get { settings.securitySettingsSaveError }
        set { settings.securitySettingsSaveError = newValue }
    }
}
