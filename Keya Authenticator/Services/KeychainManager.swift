import CommonCrypto
import Foundation
import LocalAuthentication
import Security

enum KeychainManager {
    // MARK: - Shared Constants

    static let service = Constants.keychainService

    static let accessibility = kSecAttrAccessibleWhenUnlockedThisDeviceOnly

    static let biometricPrompt = String(localized: "Unlock your 2FA tokens")

    // MARK: - Lockout Account Keys

    static let pinLockoutAccount = "pin_lockout_state"

    static let biometricLockoutAccount = "biometric_lockout"

    // MARK: - Background Timestamp

    private static let backgroundTimestampAccount = "app_background_timestamp"

    static func deleteBackgroundTimestamp() {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: backgroundTimestampAccount,
        ]
        SecItemDelete(query as CFDictionary)
    }

    // MARK: - Query Builder

    static func makeQuery(
        account: String? = nil,
        matchLimit: CFString = kSecMatchLimitAll,
        returnData: Bool = true,
        returnAttributes: Bool = false,
        authContext: LAContext? = nil
    ) -> [String: Any] {
        var query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecMatchLimit as String: matchLimit,
        ]
        if let account {
            query[kSecAttrAccount as String] = account
        }
        if returnData {
            query[kSecReturnData as String] = true
        }
        if returnAttributes {
            query[kSecReturnAttributes as String] = true
        }
        if let context = authContext {
            context.localizedReason = biometricPrompt
            query[kSecUseAuthenticationContext as String] = context
        }
        return query
    }

    // MARK: - Test Failure Injection

    #if DEBUG
        static var testFailSaveTokenIDs: Set<UUID> = []

        static var testFailDeleteAfterCount: Int?

        static var testFailSaveLockoutState = false
    #endif
}
