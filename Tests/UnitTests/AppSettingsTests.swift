import Security
import XCTest
@testable import Keya_Authenticator

final class AppSettingsTests: XCTestCase {

    // MARK: - Setup / Teardown

    override func setUp() {
        super.setUp()
        KeychainManager.deleteSecuritySettings()
        KeychainManager.deleteBiometricFingerprint()
        UserDefaults.standard.removeObject(forKey: "biometricActivated")
    }

    override func tearDown() {
        KeychainManager.deleteSecuritySettings()
        KeychainManager.deleteBiometricFingerprint()
        UserDefaults.standard.removeObject(forKey: "biometricActivated")
        super.tearDown()
    }

    // MARK: - Reinstall desync (regression for Face ID bug)

    func testReinstall_keychainHasBiometricTrue_userDefaultsHasNoBiometricActivated_resetsToFalse() throws {
        try KeychainManager.saveSecuritySettings(
            KeychainManager.SecuritySettings(
                isAuthenticationEnabled: true,
                useBiometricAuthentication: true,
                lockGracePeriod: 30
            )
        )
        UserDefaults.standard.removeObject(forKey: "biometricActivated")

        let settings = AppSettings()

        XCTAssertFalse(
            settings.useBiometricAuthentication,
            "useBiometricAuthentication must be false when biometricActivated is absent: " +
            "stale Keychain value from before reinstall must not activate Face ID silently"
        )
        XCTAssertFalse(
            settings.biometricActivated,
            "biometricActivated must remain false (UserDefaults was wiped on reinstall)"
        )
    }

    // MARK: - Normal (non-reinstall) cases

    func testNormalLaunch_bothFlagsTrue_biometricStaysEnabled() throws {
        try KeychainManager.saveSecuritySettings(
            KeychainManager.SecuritySettings(
                isAuthenticationEnabled: true,
                useBiometricAuthentication: true,
                lockGracePeriod: 30
            )
        )
        UserDefaults.standard.set(true, forKey: "biometricActivated")

        let settings = AppSettings()

        XCTAssertTrue(settings.useBiometricAuthentication)
        XCTAssertTrue(settings.biometricActivated)
    }

    func testNormalLaunch_bothFlagsFalse_biometricStaysDisabled() throws {
        try KeychainManager.saveSecuritySettings(
            KeychainManager.SecuritySettings(
                isAuthenticationEnabled: false,
                useBiometricAuthentication: false,
                lockGracePeriod: 30
            )
        )
        UserDefaults.standard.set(false, forKey: "biometricActivated")

        let settings = AppSettings()

        XCTAssertFalse(settings.useBiometricAuthentication)
        XCTAssertFalse(settings.biometricActivated)
    }

    func testOppositeDesync_keychainFalse_userDefaultsTrue_biometricOff() throws {
        try KeychainManager.saveSecuritySettings(
            KeychainManager.SecuritySettings(
                isAuthenticationEnabled: true,
                useBiometricAuthentication: false,
                lockGracePeriod: 30
            )
        )
        UserDefaults.standard.set(true, forKey: "biometricActivated")

        let settings = AppSettings()

        XCTAssertFalse(
            settings.useBiometricAuthentication,
            "AND logic: false && true must be false"
        )
    }

    // MARK: - lockGracePeriod preserved through sync

    func testReinstallDesync_lockGracePeriodPreserved() throws {
        try KeychainManager.saveSecuritySettings(
            KeychainManager.SecuritySettings(
                isAuthenticationEnabled: true,
                useBiometricAuthentication: true,
                lockGracePeriod: 5
            )
        )
        UserDefaults.standard.removeObject(forKey: "biometricActivated")

        let settings = AppSettings()

        XCTAssertEqual(settings.lockGracePeriod, 5,
                       "lockGracePeriod must survive the biometric sync correction")
    }

    // MARK: - What launch writes back

    func testLaunchCorrection_isSavedWithFinalValues() throws {
        try KeychainManager.saveSecuritySettings(
            KeychainManager.SecuritySettings(
                isAuthenticationEnabled: true,
                useBiometricAuthentication: true,
                lockGracePeriod: 15
            )
        )
        UserDefaults.standard.removeObject(forKey: "biometricActivated")

        _ = AppSettings()

        let saved = KeychainManager.loadSecuritySettings()
        XCTAssertTrue(saved.isAuthenticationEnabled)
        XCTAssertFalse(saved.useBiometricAuthentication, "The corrected biometric flag must be saved")
        XCTAssertEqual(saved.lockGracePeriod, 15, "Unrelated values must be saved unchanged")
    }

    func testLaunchMigratesMissingGracePeriodFromUserDefaults() throws {
        try KeychainManager.saveSecuritySettings(
            KeychainManager.SecuritySettings(
                isAuthenticationEnabled: true,
                useBiometricAuthentication: false,
                lockGracePeriod: nil
            )
        )
        UserDefaults.standard.set(60, forKey: "lockGracePeriod")
        defer { UserDefaults.standard.removeObject(forKey: "lockGracePeriod") }

        let settings = AppSettings()

        XCTAssertEqual(settings.lockGracePeriod, 60)
        XCTAssertEqual(KeychainManager.loadSecuritySettings().lockGracePeriod, 60)
    }

    // MARK: - Launch keeps the vault

    func testLaunchWithoutInstallSentinelKeepsTokens() throws {
        var secret = Data("KeepMe".utf8)
        while secret.count < 10 { secret.append(0) }
        let token = Token(name: "KeepMe", issuer: "Example", secret: secret, type: .totp, period: 30, counter: nil)
        try KeychainManager.saveToken(token)
        defer { try? KeychainManager.deleteToken(id: token.id) }
        let sentinel: [CFString: Any] = [
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: Constants.keychainService,
            kSecAttrAccount: "app.installSentinel",
        ]
        SecItemDelete(sentinel as CFDictionary)

        _ = AppSettings()

        XCTAssertTrue(try KeychainManager.loadAllTokens().contains { $0.id == token.id })
    }
}
