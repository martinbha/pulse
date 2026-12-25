import Foundation
import ServiceManagement

enum LaunchAtLoginRegistrationStatus: Equatable {
    case notRegistered
    case enabled
    case requiresApproval
    case notFound
    case unavailable(String)
}

struct LaunchAtLoginFailure: LocalizedError, Equatable {
    let message: String
    let recovery: String

    var errorDescription: String? { message }
    var recoverySuggestion: String? { recovery }
}

@MainActor
struct LaunchAtLoginService {
    typealias StatusProvider = () -> LaunchAtLoginRegistrationStatus
    typealias Mutation = () throws -> Void

    private let application: ApplicationLocationHealth
    private let statusProvider: StatusProvider
    private let register: Mutation
    private let unregister: Mutation

    init(
        application: ApplicationLocationHealth,
        statusProvider: @escaping StatusProvider,
        register: @escaping Mutation,
        unregister: @escaping Mutation
    ) {
        self.application = application
        self.statusProvider = statusProvider
        self.register = register
        self.unregister = unregister
    }

    static func live(
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser,
        bundleURL: URL = Bundle.main.bundleURL
    ) -> LaunchAtLoginService {
        let application = SetupHealthClassifier.applicationLocation(
            bundleURL: bundleURL,
            homeDirectory: homeDirectory
        )
        return LaunchAtLoginService(
            application: application,
            statusProvider: {
                registrationStatus(from: SMAppService.mainApp.status)
            },
            register: {
                try SMAppService.mainApp.register()
            },
            unregister: {
                try SMAppService.mainApp.unregister()
            }
        )
    }

    var health: LaunchAtLoginHealth {
        if let unavailableReason {
            return .unavailable(unavailableReason)
        }

        switch statusProvider() {
        // A fresh bundle may report notFound until its first registration.
        case .notRegistered, .notFound: return .notRegistered
        case .enabled: return .enabled
        case .requiresApproval: return .requiresApproval
        case .unavailable(let reason): return .unavailable(reason)
        }
    }

    private static let preferenceKey = "launchAtLogin"

    func reconcileAtStartup(defaults: UserDefaults = .standard) {
        // Existing installations have no saved choice. Leave their login item alone.
        guard let desired = defaults.object(forKey: Self.preferenceKey) as? Bool else { return }
        do {
            try apply(desired)
        } catch {
            NSLog("Could not reconcile Launch at Login: %@", error.localizedDescription)
        }
    }

    @discardableResult
    func setEnabled(_ enabled: Bool, defaults: UserDefaults = .standard) throws -> LaunchAtLoginHealth {
        let result = try apply(enabled)
        defaults.set(enabled, forKey: Self.preferenceKey)
        return result
    }

    @discardableResult
    private func apply(_ enabled: Bool) throws -> LaunchAtLoginHealth {
        let initial = health
        if case .unavailable(let reason) = initial {
            throw unavailableFailure(reason)
        }
        guard initial.isConfigured != enabled else { return initial }

        var mutationError: Error?
        do {
            if enabled {
                try register()
            } else {
                try unregister()
            }
        } catch {
            mutationError = error
        }

        // macOS can accept a registration pending approval even when register throws.
        let result = health
        if case .unavailable(let reason) = result {
            throw unavailableFailure(reason)
        }
        guard result.isConfigured == enabled else {
            let detail = mutationError.map { " " + $0.localizedDescription } ?? ""
            throw LaunchAtLoginFailure(
                message: enabled
                    ? "Pulse could not be added to Launch at Login."
                    : "Pulse could not be removed from Launch at Login.",
                recovery: (enabled
                    ? "Move Pulse to an Applications folder, reopen it, and retry."
                    : "Open System Settings → General → Login Items and remove Pulse.") + detail
            )
        }
        return result
    }

    private var unavailableReason: String? {
        switch application {
        case .unbundled:
            return "Launch at Login requires the packaged Pulse app. Build and open the application bundle instead of running the bare Swift package executable."
        case .translocated:
            return "Move Pulse to /Applications or ~/Applications, reopen it, and retry."
        case .applications, .userApplications, .other:
            return nil
        }
    }

    private func unavailableFailure(_ reason: String) -> LaunchAtLoginFailure {
        LaunchAtLoginFailure(
            message: "Launch at Login is unavailable.",
            recovery: reason
        )
    }

    private static func registrationStatus(
        from status: SMAppService.Status
    ) -> LaunchAtLoginRegistrationStatus {
        switch status {
        case .notRegistered: return .notRegistered
        case .enabled: return .enabled
        case .requiresApproval: return .requiresApproval
        case .notFound: return .notFound
        @unknown default:
            return .unavailable("macOS returned an unknown Launch at Login state.")
        }
    }
}

extension LaunchAtLoginHealth {
    var isConfigured: Bool {
        switch self {
        case .enabled, .requiresApproval:
            return true
        case .notRegistered, .unavailable:
            return false
        }
    }
}

enum LaunchAtLoginPresentation {
    static func isOn(_ health: LaunchAtLoginHealth) -> Bool { health.isConfigured }

    static func canChange(_ health: LaunchAtLoginHealth) -> Bool {
        switch health {
        case .notRegistered, .enabled, .requiresApproval:
            return true
        case .unavailable:
            return false
        }
    }

    static func label(_ health: LaunchAtLoginHealth) -> String {
        switch health {
        case .notRegistered: return "Off"
        case .enabled: return "On"
        case .requiresApproval: return "Approval required"
        case .unavailable: return "Unavailable"
        }
    }

    static func guidance(_ health: LaunchAtLoginHealth) -> String {
        switch health {
        case .notRegistered:
            return "Start Pulse automatically after you sign in to this Mac."
        case .enabled:
            return "Pulse will start automatically after you sign in."
        case .requiresApproval:
            return "Allow Pulse in System Settings → General → Login Items."
        case .unavailable(let reason):
            return reason
        }
    }
}
