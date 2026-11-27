import SwiftUI

extension EnvironmentValues {
    @Entry var eraseKeyaData: (() throws -> Void)?
}

extension View {
    func forgotPINAlerts(_ reset: ForgottenPINReset, message: Text) -> some View {
        modifier(ForgotPINAlerts(reset: reset, message: message))
    }
}

private struct ForgotPINAlerts: ViewModifier {
    @Bindable var reset: ForgottenPINReset
    let message: Text

    func body(content: Content) -> some View {
        content
            .alert("Erase Keya's data?", isPresented: $reset.showingConfirmation) {
                Button("Erase", role: .destructive) {
                    Task { await reset.erase() }
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                message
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
