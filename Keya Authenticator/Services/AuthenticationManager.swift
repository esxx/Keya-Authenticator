import Combine
import LocalAuthentication
import SwiftUI

@Observable
final class AuthenticationManager {
    nonisolated deinit {}

    private var unsavedPINLockout: KeychainManager.LockoutState?

    static let pinLength = 6

    // MARK: - Biometric Info

    var isBiometricAvailable: Bool {
        let ctx = LAContext()
        var err: NSError?
        return ctx.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &err)
    }

    private static let biometryType: LABiometryType = {
        let ctx = LAContext()
        _ = ctx.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: nil)
        return ctx.biometryType
    }()

    var biometricDisplayName: String {
        Self.biometryType == .faceID ? String(localized: "Face ID") : String(localized: "Touch ID")
    }

    var biometricIcon: String {
        Self.biometryType == .faceID ? "faceid" : "touchid"
    }

    var usesFaceID: Bool {
        Self.biometryType == .faceID
    }

    // MARK: - System Biometric Lockout Check

    var isSystemBiometricLockedOut: Bool {
        let ctx = LAContext()
        var err: NSError?
        if !ctx.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &err),
           let laErr = err as? LAError, laErr.code == .biometryLockout
        {
            return true
        }
        return false
    }

    // MARK: - Device Passcode

    var isDevicePasscodeSet: Bool {
        #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("-UITestNoDevicePasscode") {
                return false
            }
        #endif
        var err: NSError?
        if LAContext().canEvaluatePolicy(.deviceOwnerAuthentication, error: &err) {
            return true
        }
        return (err as? LAError)?.code != .passcodeNotSet
    }

    // MARK: - Biometric Fingerprint Tracking

    private func currentBiometricDomainState() -> Data? {
        let ctx = LAContext()
        guard ctx.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: nil) else { return nil }
        return ctx.domainState.biometry.stateHash
    }

    var hasBiometricFingerprintChanged: Bool {
        let ctx = LAContext()
        var error: NSError?
        let available = ctx.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &error)
        let lockedOut = !available && (error as? LAError)?.code == .biometryLockout
        return BiometricBaseline.hasChanged(
            stored: KeychainManager.loadBiometricFingerprint(),
            current: available || lockedOut ? ctx.domainState.biometry.stateHash : nil,
            lockedOut: lockedOut
        )
    }

    func updateBiometricFingerprint() {
        guard let fp = currentBiometricDomainState() else { return }
        KeychainManager.saveBiometricFingerprint(fp)
    }

    func saveCurrentBiometricBaselineIfNeeded() {
        guard KeychainManager.loadBiometricFingerprint() == nil,
              let fp = currentBiometricDomainState() else { return }
        KeychainManager.saveBiometricFingerprint(fp)
    }

    func clearBiometricFingerprint() {
        KeychainManager.deleteBiometricFingerprint()
    }

    // MARK: - Biometric Authentication

    func authenticateWithBiometrics() async throws {
        if isSystemBiometricLockedOut {
            throw AuthenticationError.biometricLockedWithGuidance
        }
        if hasBiometricFingerprintChanged {
            throw AuthenticationError.biometricFingerprintChanged
        }

        let context = LAContext()
        do {
            let success = try await context.evaluatePolicy(
                .deviceOwnerAuthenticationWithBiometrics,
                localizedReason: String(localized: "Unlock your 2FA tokens")
            )
            guard success else {
                throw AuthenticationError.biometricFailed
            }
        } catch let error as LAError {
            switch error.code {
            case .userCancel, .systemCancel:
                throw AuthenticationError.userCancelled
            case .biometryLockout:
                throw AuthenticationError.biometricLockedWithGuidance
            case .biometryNotAvailable, .biometryNotEnrolled, .passcodeNotSet:
                throw AuthenticationError.biometricNotAvailable
            default:
                throw AuthenticationError.biometricFailed
            }
        } catch {
            throw AuthenticationError.biometricFailed
        }
    }

    // MARK: - PIN Lockout Constants

    private static let softLockoutThreshold = 5
    private static let hardLockoutThreshold = 10
    private static let softLockoutDuration: TimeInterval = 30
    private static let hardLockoutDuration: TimeInterval = 5 * 60

    // MARK: - PIN Authentication

    // MARK: - PIN Auth Result

    enum PINAuthResult {
        case success
        case successBiometricChanged
    }

    @discardableResult
    func authenticateWithPIN(_ pin: String) throws -> PINAuthResult {
        var state = try currentPINLockoutState()
        if let lockedUntil = state.lockoutUntil, lockedUntil > Date() {
            throw AuthenticationError.pinLocked(until: lockedUntil)
        }

        guard let result = try KeychainManager.verifyPIN(pin) else {
            throw AuthenticationError.noPINSet
        }

        if result {
            state = KeychainManager.LockoutState(failedAttempts: 0, lockoutUntil: nil, lastFailedAttempt: nil)
            try KeychainManager.saveLockoutState(state, account: KeychainManager.pinLockoutAccount)
            unsavedPINLockout = nil

            if hasBiometricFingerprintChanged {
                return .successBiometricChanged
            }
            updateBiometricFingerprint()
            return .success
        } else {
            state.failedAttempts += 1
            state.lastFailedAttempt = Date()
            if state.failedAttempts >= Self.hardLockoutThreshold {
                state.lockoutUntil = Date().addingTimeInterval(Self.hardLockoutDuration)
            } else if state.failedAttempts >= Self.softLockoutThreshold {
                state.lockoutUntil = Date().addingTimeInterval(Self.softLockoutDuration)
            }
            do {
                try KeychainManager.saveLockoutState(state, account: KeychainManager.pinLockoutAccount)
                unsavedPINLockout = nil
            } catch {
                unsavedPINLockout = state
                throw error
            }
            throw AuthenticationError.invalidPIN
        }
    }

    private func currentPINLockoutState() throws -> KeychainManager.LockoutState {
        let stored = try KeychainManager.loadLockoutState(account: KeychainManager.pinLockoutAccount)
        guard let unsaved = unsavedPINLockout, unsaved.failedAttempts > stored.failedAttempts else { return stored }
        return unsaved
    }

    func lockoutAfterNextFailure() -> TimeInterval? {
        guard let state = try? currentPINLockoutState() else {
            return nil
        }
        switch state.failedAttempts + 1 {
        case Self.softLockoutThreshold: return Self.softLockoutDuration
        case Self.hardLockoutThreshold: return Self.hardLockoutDuration
        default: return nil
        }
    }

    func pinLockoutSecondsRemaining() -> Int? {
        guard let state = try? currentPINLockoutState(),
              let lockedUntil = state.lockoutUntil,
              lockedUntil > Date() else { return nil }
        return max(0, Int(lockedUntil.timeIntervalSinceNow.rounded(.toNearestOrAwayFromZero)))
    }

    func setPIN(_ pin: String, confirmPin: String, allowOverwrite: Bool = false) throws {
        guard pin == confirmPin, pin.count == Self.pinLength,
              pin.allSatisfy(\.isNumber) else { throw AuthenticationError.invalidPIN }
        try KeychainManager.savePIN(pin, allowOverwrite: allowOverwrite)
        unsavedPINLockout = nil
        saveCurrentBiometricBaselineIfNeeded()
    }

    func removePIN() throws {
        try KeychainManager.deletePIN()
    }

    // MARK: - Full Reset

    func performReset(tokenStore: TokenStore, settings: AppSettings) throws {
        try tokenStore.deleteAll()
        try removePIN()
        clearBiometricFingerprint()
        try? KeychainManager.deleteLockoutState(account: KeychainManager.pinLockoutAccount)
        try? KeychainManager.deleteLockoutState(account: KeychainManager.biometricLockoutAccount)
        KeychainManager.deleteBackgroundTimestamp()
        settings.resetToDefaults()
    }

    // MARK: - Lockout Message

    static func lockoutMessage(seconds: Int) -> String {
        if seconds >= 60 {
            return String(localized: "Too many attempts. Try again in \(seconds / 60)m \(seconds % 60)s.")
        } else {
            return String(localized: "Too many attempts. Try again in \(seconds)s.")
        }
    }

    // MARK: - Error Types

    enum AuthenticationError: Error {
        case invalidPIN
        case noPINSet
        case pinLocked(until: Date)
        case biometricFailed
        case biometricNotAvailable
        case biometricLockedWithGuidance
        case biometricFingerprintChanged
        case userCancelled
    }
}

// MARK: - Error Descriptions

extension AuthenticationManager.AuthenticationError {
    var localizedDescription: String {
        switch self {
        case .invalidPIN:
            return String(localized: "Incorrect PIN")
        case .noPINSet:
            return String(localized: "No PIN is set")
        case let .pinLocked(until):
            let seconds = Int(until.timeIntervalSinceNow.rounded(.up))
            return AuthenticationManager.lockoutMessage(seconds: max(0, seconds))
        case .biometricFailed:
            return String(localized: "Biometric authentication failed")
        case .biometricNotAvailable:
            return String(localized: "Biometric authentication is not available")
        case .biometricLockedWithGuidance:
            return String(
                localized: "Biometric authentication is locked. Please unlock your device with your passcode and try again."
            )
        case .biometricFingerprintChanged:
            return String(localized: "Biometric database changed. Please authenticate with PIN first.")
        case .userCancelled:
            return String(localized: "Authentication cancelled")
        }
    }
}
