import Testing

@testable import PulseCore

@Suite struct LaunchAtLoginServiceTests {
    @Test @MainActor func enablingAndDisablingConfirmTheResultingSystemState() {
        let enabled = LaunchAtLoginServiceFixtures.enablingPackagedApplication()
        let disabled = LaunchAtLoginServiceFixtures.disablingPackagedApplication()

        #expect(enabled.health == .enabled)
        #expect(enabled.registerCount == 1)
        #expect(enabled.unregisterCount == 0)
        #expect(enabled.failure == nil)
        #expect(disabled.health == .notRegistered)
        #expect(disabled.registerCount == 0)
        #expect(disabled.unregisterCount == 1)
        #expect(disabled.failure == nil)
    }

    @Test @MainActor func repeatedEnableIsIdempotent() {
        let snapshot = LaunchAtLoginServiceFixtures.enablingAlreadyEnabledApplication()

        #expect(snapshot.health == .enabled)
        #expect(snapshot.registerCount == 0)
        #expect(snapshot.failure == nil)
    }

    @Test @MainActor func pendingApprovalShowsLoginItemsGuidance() {
        let snapshot = LaunchAtLoginServiceFixtures.approvalRequiredAfterRegistration()

        #expect(snapshot.health == .requiresApproval)
        #expect(snapshot.registerCount == 1)
        #expect(snapshot.failure == nil)
        #expect(LaunchAtLoginPresentation.guidance(.requiresApproval).contains("Login Items"))
    }

    @Test @MainActor func bareExecutableDoesNotClaimRegistrationSucceeded() {
        let snapshot = LaunchAtLoginServiceFixtures.bareExecutableCannotRegister()

        #expect(snapshot.registerCount == 0)
        #expect(snapshot.health == .unavailable(
            "Launch at Login requires the packaged Pulse app. Build and open the application bundle instead of running the bare Swift package executable."
        ))
        #expect(snapshot.failure?.recovery.contains("packaged Pulse app") == true)
    }

    @Test @MainActor func startupReconcilesOnlyExplicitChoices() throws {
        let state = LaunchAtLoginServiceState(status: .enabled)
        defer { state.clearDefaults() }
        let defaults = state.defaults
        let service = state.makeService()
        service.reconcileAtStartup(defaults: defaults)
        #expect(state.unregisterCount == 0)

        state.status = .notFound
        #expect(service.health == .notRegistered)
        #expect(LaunchAtLoginPresentation.canChange(service.health))
        state.registeredStatus = .requiresApproval
        try service.setEnabled(true, defaults: defaults)
        service.reconcileAtStartup(defaults: defaults)
        #expect(state.registerCount == 1)

        state.status = .notFound
        service.reconcileAtStartup(defaults: defaults)
        #expect(state.registerCount == 2)
        try service.setEnabled(false, defaults: defaults)
        state.status = .enabled
        service.reconcileAtStartup(defaults: defaults)
        #expect(state.unregisterCount == 2)
    }

    @Test @MainActor func registrationErrorsStayActionable() {
        let rejected = LaunchAtLoginServiceFixtures.registrationFailure()
        #expect(rejected.registerCount == 1)
        #expect(rejected.health == .notRegistered)
        #expect(rejected.failure?.message.contains("could not be added") == true)
        #expect(rejected.failure?.recovery.contains("rejected the request") == true)
    }

    @Test @MainActor func registrationErrorUsesTheResultingApprovalState() {
        let snapshot = LaunchAtLoginServiceFixtures.registrationFailureRequiringApproval()

        #expect(snapshot.health == .requiresApproval)
        #expect(snapshot.failure == nil)
        #expect(LaunchAtLoginPresentation.guidance(.requiresApproval).contains("Login Items"))
    }

    @Test func presentationReflectsRegistrationAndDevelopmentStates() {
        let snapshot = LaunchAtLoginServiceFixtures.presentation()

        #expect(!snapshot.notRegisteredIsOn)
        #expect(snapshot.enabledIsOn)
        #expect(snapshot.approvalIsOn)
        #expect(!snapshot.unavailableCanChange)
        #expect(snapshot.developmentGuidance == "Development build")
    }
}
