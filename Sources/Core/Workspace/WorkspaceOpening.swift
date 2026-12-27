@MainActor
public final class WorkspaceOpening {
    private var opening: Task<Void, Never>?
    private var approvedSetup: Task<Void, Never>?

    public init() {}

    public func begin<Plan: Sendable>(
        prepare: @escaping @MainActor () async -> Plan,
        setup: @escaping @MainActor (Plan) async -> Void,
        launch: @escaping @MainActor () async -> String?,
        finish: @escaping @MainActor (String?) async -> Void
    ) {
        opening?.cancel()
        opening = Task {
            let plan = await prepare()
            await approvedSetup?.value
            if !Task.isCancelled { await setup(plan) }
            await finish(Task.isCancelled ? nil : await launch())
        }
    }

    public func runApproved(_ setup: @escaping @MainActor () async -> Void) {
        approvedSetup = Task { await setup() }
    }

    public func cancel() {
        opening?.cancel()
        opening = nil
        approvedSetup?.cancel()
        approvedSetup = nil
    }
}
