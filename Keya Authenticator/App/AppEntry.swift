import SwiftUI
import UniformTypeIdentifiers

@main
struct AppEntry: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) var appDelegate

    @State private var tokenStore: TokenStore
    @State private var authenticationManager: AuthenticationManager
    @State private var settings: AppSettings
    @State private var appViewModel: AppCoordinator
    @State private var totpClock = TOTPClock()
    @State private var captureGuard = ScreenCaptureGuard()
    @State private var privacyCover = PrivacyCoverWindow()

    init() {
        let tokenStore = TokenStore()
        let authenticationManager = AuthenticationManager()
        let settings = AppSettings()
        _tokenStore = State(initialValue: tokenStore)
        _authenticationManager = State(initialValue: authenticationManager)
        _settings = State(initialValue: settings)
        _appViewModel = State(initialValue: AppCoordinator(
            tokenStore: tokenStore,
            authenticationManager: authenticationManager,
            settings: settings
        ))
    }

    var body: some Scene {
        WindowGroup {
            ZStack {
                switch appViewModel.appState {
                case .loading:
                    Constants.Colors.background.ignoresSafeArea()

                case .pinSetup:
                    ZStack {
                        Constants.Colors.background.ignoresSafeArea()
                        PINSetupView(
                            authenticationManager: authenticationManager,
                            onComplete: { appViewModel.completePINSetup() }
                        )
                    }

                case .appUnlock:
                    ZStack {
                        Constants.Colors.background.ignoresSafeArea()
                        AuthenticationView(
                            authenticationManager: authenticationManager,
                            settings: settings,
                            onUnlock: { appViewModel.completeUnlock() },
                            onResetRequested: { try appViewModel.resetEverything() }
                        )
                    }

                case .main:
                    MainContentView(
                        viewModel: appViewModel.mainContentViewModel,
                        onResetRequested: { try appViewModel.resetEverything() }
                    )
                }
            }
            .environment(totpClock)
            .preferredColorScheme(settings.appTheme.colorScheme)
            .onAppear {
                appViewModel.determineInitialState()
            }
            .onOpenURL { url in
                appViewModel.handleIncomingURL(url)
            }
            .onReceive(NotificationCenter.default.publisher(for: UIApplication.willResignActiveNotification)) { _ in
                appViewModel.showPrivacyOverlay = true
                privacyCover.setVisible(true, colorScheme: settings.appTheme.colorScheme)
            }
            .onChange(of: appViewModel.showPrivacyOverlay || captureGuard.isCapturing, initial: true) { _, covered in
                privacyCover.setVisible(covered, colorScheme: settings.appTheme.colorScheme)
            }
            .onReceive(NotificationCenter.default.publisher(for: UIApplication.didEnterBackgroundNotification)) { _ in
                appViewModel.handleAppBackground()
            }
            .onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in
                appViewModel.handleAppBecameActive()
            }
        }
    }
}

// MARK: - PINSetupView

struct PINSetupView: View {
    let onComplete: () -> Void

    @State private var viewModel: PINSetupViewModel
    @State private var pinFocused = false

    init(authenticationManager: AuthenticationManager, onComplete: @escaping () -> Void) {
        self.onComplete = onComplete
        _viewModel = State(initialValue: PINSetupViewModel(authenticationManager: authenticationManager))
    }

    var body: some View {
        VStack(spacing: 0) {
            Spacer()

            Image("AppIconImage").resizable().scaledToFit()
                .frame(width: 64, height: 64)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                .padding(.bottom, 20)

            Text("app.name").font(.title2.weight(.medium)).padding(.bottom, 4)

            Text(viewModel.step == .enter ? String(localized: "Create a 6-digit PIN") : String(localized: "Confirm"))
                .font(.subheadline).foregroundColor(.secondary).padding(.bottom, 32)

            PINEntryView(
                pin: $viewModel.pinText,
                isFocused: $pinFocused,
                prompt: viewModel.step == .enter
                    ? String(localized: "Create a 6-digit PIN")
                    : String(localized: "Confirm PIN"),
                errorMessage: viewModel.errorMessage,
                shakeTrigger: viewModel.shakeTrigger,
                onComplete: advance
            )

            Text(
                "Choose any 6 digits just for Keya. This isn't your iPhone passcode. Remember it: if you forget it, the only way back in is to erase Keya's data."
            )
            .font(.footnote)
            .foregroundColor(.secondary)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 32)
            .padding(.top, 24)

            Spacer()
            Spacer().frame(height: 48)
        }
        .contentShape(Rectangle())
        .onTapGesture { pinFocused = true }
        .onAppear {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { pinFocused = true }
        }
        .onChange(of: viewModel.step) { _, _ in
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { pinFocused = true }
        }
    }

    private func advance() {
        var saved = false
        withAnimation { saved = viewModel.advance() }
        if saved {
            onComplete()
        }
    }
}

#Preview { PINSetupView(authenticationManager: AuthenticationManager(), onComplete: {}) }
