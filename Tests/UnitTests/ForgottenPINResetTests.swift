import LocalAuthentication
import XCTest
@testable import Keya_Authenticator

@MainActor
final class ForgottenPINResetTests: XCTestCase {
    private var viewModel: AuthenticationViewModel!
    private var resetCount = 0

    override func setUp() {
        super.setUp()
        resetCount = 0
        viewModel = AuthenticationViewModel(authenticationManager: AuthenticationManager(), settings: AppSettings())
        viewModel.onResetRequested = { [unowned self] in resetCount += 1 }
    }

    override func tearDown() {
        viewModel = nil
        super.tearDown()
    }

    func testCancelledOrFailedDeviceAuthenticationNeverResets() async {
        for code in [LAError.Code.userCancel, .appCancel, .systemCancel, .authenticationFailed, .userFallback] {
            viewModel.confirmDeviceOwner = { _ in LAError(code) }
            await viewModel.eraseAfterForgottenPIN()
        }
        XCTAssertEqual(resetCount, 0)
        XCTAssertNil(viewModel.forgotPINMessage)
    }

    func testMissingDevicePasscodeExplainsAndNeverResets() async {
        viewModel.confirmDeviceOwner = { _ in LAError(.passcodeNotSet) }
        await viewModel.eraseAfterForgottenPIN()
        XCTAssertEqual(resetCount, 0)
        XCTAssertNotNil(viewModel.forgotPINMessage)
    }

    func testConfirmedDeviceOwnerResets() async {
        viewModel.confirmDeviceOwner = { _ in nil }
        await viewModel.eraseAfterForgottenPIN()
        XCTAssertEqual(resetCount, 1)
    }
}
