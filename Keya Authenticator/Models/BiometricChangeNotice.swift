import Foundation

nonisolated enum BiometricChangeNotice: Equatable {
    case changed
    case unavailable(usesFaceID: Bool)

    init(biometricsAvailable: Bool, usesFaceID: Bool) {
        self = biometricsAvailable ? .changed : .unavailable(usesFaceID: usesFaceID)
    }

    var title: String {
        switch self {
        case .changed: String(localized: "Biometric database changed")
        case .unavailable: String(localized: "Biometric unlock turned off")
        }
    }

    var message: String {
        switch self {
        case .changed:
            String(
                localized: "The Face ID / Touch ID database on this device has changed since you last unlocked Keya. Biometric unlock has been disabled as a security precaution. You can re-enable it in Settings → App lock once you've confirmed the change was made by you."
            )
        case .unavailable(usesFaceID: true):
            String(
                localized: "Biometric unlock has been turned off, so Keya can't use Face ID right now. To use it again, make sure Face ID is set up and allowed for Keya in iOS Settings → Face ID & Passcode → Other Apps, then turn it on in Keya's Settings → App lock."
            )
        case .unavailable(usesFaceID: false):
            String(
                localized: "Biometric unlock has been turned off, so Keya can't use Touch ID right now. To use it again, make sure Touch ID is set up in iOS Settings → Touch ID & Passcode, then turn it on in Keya's Settings → App lock."
            )
        }
    }
}
