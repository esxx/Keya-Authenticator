import SwiftUI

extension EnvironmentValues {
    @Entry var eraseKeyaData: (() throws -> Void)?
}

extension View {
    func forgotPINAlerts(_ reset: ForgottenPINReset) -> some View {
        modifier(ForgotPINAlerts(reset: reset))
    }
}

private struct ForgotPINAlerts: ViewModifier {
    @Bindable var reset: ForgottenPINReset

    func body(content: Content) -> some View {
        content
            .alert("Erase Keya's data?", isPresented: $reset.showingConfirmation) {
                Button("Erase", role: .destructive) {
                    Task { await reset.erase() }
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text(
                    "Without your PIN, the only way back into Keya is to erase all of its data, including every token. Your iPhone confirms it's you first. If you have a backup, you can import it after you set a new PIN."
                )
            }
            .alert("Couldn't erase Keya's data", isPresented: Binding(
                get: { reset.message != nil },
                set: {
                    if !$0 {
                        reset.message = nil
                    }
                }
            )) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(reset.message ?? "")
            }
    }
}
