import Foundation
import Observation
import ServiceManagement

public enum LaunchAtLoginStatus: Equatable, Sendable {
    case enabled
    case disabled
    case requiresApproval
}

public protocol LaunchAtLoginControlling: Sendable {
    func currentStatus() -> LaunchAtLoginStatus
    func setEnabled(_ enabled: Bool) throws
    @MainActor func openSystemSettings()
}

public struct SystemLaunchAtLoginController: LaunchAtLoginControlling {
    public init() {}

    public func currentStatus() -> LaunchAtLoginStatus {
        switch SMAppService.mainApp.status {
        case .enabled:
            return .enabled
        case .requiresApproval:
            return .requiresApproval
        case .notRegistered, .notFound:
            return .disabled
        @unknown default:
            return .disabled
        }
    }

    public func setEnabled(_ enabled: Bool) throws {
        if enabled {
            try SMAppService.mainApp.register()
        } else {
            try SMAppService.mainApp.unregister()
        }
    }

    @MainActor
    public func openSystemSettings() {
        SMAppService.openSystemSettingsLoginItems()
    }
}

@MainActor
@Observable
public final class LaunchAtLoginModel {
    private let controller: any LaunchAtLoginControlling

    public private(set) var status: LaunchAtLoginStatus
    public private(set) var errorMessage: String?

    public var isEnabled: Bool {
        status == .enabled || status == .requiresApproval
    }

    public init(controller: any LaunchAtLoginControlling = SystemLaunchAtLoginController()) {
        self.controller = controller
        self.status = controller.currentStatus()
    }

    public func refresh() {
        status = controller.currentStatus()
        if status == .enabled {
            errorMessage = nil
        }
    }

    public func setEnabled(_ enabled: Bool) {
        errorMessage = nil
        do {
            try controller.setEnabled(enabled)
            status = controller.currentStatus()
        } catch {
            status = controller.currentStatus()
            if enabled {
                errorMessage = "Could not enable Launch at Login. Move HEIC2JPEG.app to /Applications and try again."
            } else {
                errorMessage = error.localizedDescription
            }
        }
    }

    public func openSystemSettings() {
        controller.openSystemSettings()
    }
}
