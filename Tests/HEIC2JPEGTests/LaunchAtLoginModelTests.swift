import Foundation
import XCTest
@testable import HEIC2JPEG

private final class MockLaunchAtLoginController: LaunchAtLoginControlling, @unchecked Sendable {
    var status: LaunchAtLoginStatus = .disabled
    var errorToThrow: Error?
    var didOpenSettings = false

    func currentStatus() -> LaunchAtLoginStatus {
        status
    }

    func setEnabled(_ enabled: Bool) throws {
        if let errorToThrow {
            throw errorToThrow
        }
        status = enabled ? .enabled : .disabled
    }

    @MainActor
    func openSystemSettings() {
        didOpenSettings = true
    }
}

@MainActor
final class LaunchAtLoginModelTests: XCTestCase {
    func testEnableAndDisableUpdatesStatus() {
        let controller = MockLaunchAtLoginController()
        let model = LaunchAtLoginModel(controller: controller)

        XCTAssertFalse(model.isEnabled)
        XCTAssertEqual(model.status, .disabled)

        model.setEnabled(true)
        XCTAssertTrue(model.isEnabled)
        XCTAssertEqual(model.status, .enabled)
        XCTAssertNil(model.errorMessage)

        model.setEnabled(false)
        XCTAssertFalse(model.isEnabled)
        XCTAssertEqual(model.status, .disabled)
    }

    func testRegistrationFailureSetsFriendlyErrorMessage() {
        let controller = MockLaunchAtLoginController()
        controller.errorToThrow = NSError(domain: "Test", code: 1)
        let model = LaunchAtLoginModel(controller: controller)

        model.setEnabled(true)

        XCTAssertFalse(model.isEnabled)
        XCTAssertNotNil(model.errorMessage)
        XCTAssertTrue(model.errorMessage?.contains("/Applications") == true)
    }

    func testRequiresApprovalIsTreatedAsEnabledAndOpensSettings() {
        let controller = MockLaunchAtLoginController()
        controller.status = .requiresApproval
        let model = LaunchAtLoginModel(controller: controller)

        XCTAssertTrue(model.isEnabled)
        XCTAssertEqual(model.status, .requiresApproval)

        model.openSystemSettings()
        XCTAssertTrue(controller.didOpenSettings)
    }
}
