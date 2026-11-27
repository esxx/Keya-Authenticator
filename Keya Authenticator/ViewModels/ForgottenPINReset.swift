import Foundation
import LocalAuthentication

@Observable
final class ForgottenPINReset {
    nonisolated deinit {}

    var showingConfirmation = false
    var message: String?
    @ObservationIgnored var onResetRequested: (() throws -> Void)?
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

    func erase() async {
        let error = await confirmDeviceOwner(String(localized: "Confirm it's you to erase Keya's data"))
        guard let error else {
            do {
                try onResetRequested?()
            } catch {
                message = error.localizedDescription
            }
            return
        }
        if error.code == .passcodeNotSet {
            message = String(
                localized: "Set a passcode on your iPhone first. Keya erases its data only after your iPhone confirms it's you."
            )
        }
    }
}
