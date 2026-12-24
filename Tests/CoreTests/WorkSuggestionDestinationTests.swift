import Foundation
import Testing
@testable import Core

struct SuggestionCrossingWorld {
    let world: ProfileScopeWorld
    let chat: SessionID
    let seams: WorkSuggestionLaunchSeams

    var store: Store { world.store }

    static func make(_ label: String) async throws -> Self {
        let world = try await ProfileScopeWorld.make(label)
        return Self(
            world: world, chat: try #require(world.homeAgent.sessionID), seams: WorkSuggestionLaunchSeams(store: world.store)
        )
    }

    func open(_ profiles: ProfileID...) async throws {
        for profile in profiles { try await ProfileBridgeSwitch.save(true, profile: profile, to: store) }
    }

    func suggest(_ target: WorkSuggestion.Target, fromAsk: Bool = false) async throws -> WorkSuggestion {
        let session = fromAsk ? try await store.upsert(Session(workspaceID: nil)).id : chat
        return try #require(try await store.addWorkSuggestion(WorkSuggestion(
            workspaceID: fromAsk ? nil : world.homeWorkspace.id, sessionID: session, title: "Lay it out",
            why: "Nothing is there yet.", prompt: "Lay out the package.", target: target
        )).suggestion)
    }

    func destination(_ card: WorkSuggestion, chosen: ProfileID? = nil) async throws -> WorkSuggestionDestination {
        try #require(try await WorkSuggestionDestination.of(card, chosen: chosen, active: .initial, store: store))
    }

    func startThere(_ card: WorkSuggestion) async throws -> WorkSuggestion {
        let found = try await destination(card)
        if let project = found.project { seams.admission = .success(project) }
        let plan = found.plan
        let outcome = await seams.launch().launch(card.id, as: .newWorkspace, toward: plan, store: store)
        return try #require(outcome.startedSuggestion, "\(outcome)")
    }
}

@Suite("Which profile a suggestion card lands in", .tags(.persistence), .scratchDirectory)
struct WorkSuggestionDestinationTests {
    private static let folder = "/tmp/no-such-project-here"

    @Test("one profile leaves the card as it was")
    func oneProfile() async throws {
        let fixture = try await WorkSuggestionLaunchFixture.make("destination-single")
        let card = try await fixture.suggest(target: .folder(Self.folder))

        #expect(try await WorkSuggestionDestination.of(card, active: .initial, store: fixture.store) == nil)
    }

    @Test("a new folder starts on the suggesting chat's own profile, whatever the window shows")
    func ownProfileIsTheDefault() async throws {
        let crossing = try await SuggestionCrossingWorld.make("destination-default")
        let card = try await crossing.suggest(.folder(Self.folder))

        let found = try #require(try await WorkSuggestionDestination.of(
            card, active: crossing.world.akira, store: crossing.store
        ))

        #expect(found.profile.id == .initial)
        #expect(found.reach == nil)
        #expect(Set(found.choices.map(\.id)) == [.initial, crossing.world.akira])
    }

    @Test("a card from an Ask chat starts on the active profile")
    func askDefault() async throws {
        let crossing = try await SuggestionCrossingWorld.make("destination-ask")
        let card = try await crossing.suggest(.folder(Self.folder), fromAsk: true)

        let found = try #require(try await WorkSuggestionDestination.of(
            card, active: crossing.world.akira, store: crossing.store
        ))
        let elsewhere = try #require(try await WorkSuggestionDestination.of(
            card, chosen: .initial, active: crossing.world.akira, store: crossing.store
        ))

        #expect(found.profile.id == crossing.world.akira)
        #expect(elsewhere.reach?.origin == nil)
        #expect(elsewhere.reach?.closed.map(\.id) == [.initial])
        #expect(elsewhere.reach?.linksBothSides == false)
    }

    @Test("a folder that is a project in another profile lands there and offers no choice")
    func projectElsewhere() async throws {
        let crossing = try await SuggestionCrossingWorld.make("destination-elsewhere")
        let card = try await crossing.suggest(.folder(crossing.world.farProject.path))

        let found = try await crossing.destination(card, chosen: .initial)

        #expect(found.profile.id == crossing.world.akira)
        #expect(found.project?.id == crossing.world.farProject.id)
        #expect(found.choices.isEmpty)
    }

    @Test("what works follows each profile's own switch", arguments: [(false, false), (false, true), (true, false), (true, true)])
    func reachFollowsTheSwitches(originOpen: Bool, destinationOpen: Bool) async throws {
        let crossing = try await SuggestionCrossingWorld.make("destination-switches")
        if originOpen { try await crossing.open(.initial) }
        if destinationOpen { try await crossing.open(crossing.world.akira) }
        let card = try await crossing.suggest(.folder(Self.folder))

        let found = try await crossing.destination(card, chosen: crossing.world.akira)
        let reach = try #require(found.reach)

        #expect(reach.originIsOpen == originOpen)
        #expect(reach.destinationIsOpen == destinationOpen)
        #expect(reach.linksBothSides == (originOpen && destinationOpen))
        #expect(found.plan.withMessages == (originOpen && destinationOpen))
    }

    @Test("a chat that never asks, or runs on another agent, is named as the obstacle")
    func obstacles() {
        var chat = Session(workspaceID: nil, permissionMode: .acceptEdits)
        #expect(WorkSuggestionReach.obstacle(of: chat) == nil)
        chat.permissionMode = .bypassPermissions
        #expect(WorkSuggestionReach.obstacle(of: chat) == .mode(.bypassPermissions))
        chat.agentKind = .codex
        #expect(WorkSuggestionReach.obstacle(of: chat) == .agent(.codex))
    }

    @Test("a press starts there as the owner's, linked to the chat that suggested it")
    func startsThere() async throws {
        let crossing = try await SuggestionCrossingWorld.make("destination-start")
        try await crossing.open(.initial, crossing.world.akira)
        let card = try await crossing.suggest(.folder(crossing.world.farProject.path))

        let started = try await crossing.startThere(card)

        #expect(crossing.seams.projects.map(\.id) == [crossing.world.farProject.id])
        let areAllTheOwners = crossing.seams.origins.allSatisfy { $0.isOwnerClient }
        #expect(areAllTheOwners)
        #expect(crossing.seams.admitted == [crossing.world.farProject.path])
        #expect(started.isLinked)
        #expect(crossing.seams.orders.first?.prompt.contains(card.id.rawValue) == true)
        let watches = try await crossing.store.unspentWorkspaceDoneWatches(targetWorkspaceID: WorkspaceID("w-born-1"))
        #expect(watches.map(\.watcherSessionID) == [crossing.chat])
    }

    @Test("starting without messages leaves no link and no promise to report", arguments: [true, false])
    func startsWithoutMessages(originOpen: Bool) async throws {
        let crossing = try await SuggestionCrossingWorld.make("destination-mute")
        if originOpen { try await crossing.open(.initial) }
        let card = try await crossing.suggest(.folder(crossing.world.farProject.path))

        let started = try await crossing.startThere(card)

        #expect(!started.isLinked)
        #expect(crossing.seams.orders.first?.prompt.contains(card.id.rawValue) == false)
        #expect(try await crossing.store.unspentWorkspaceDoneWatches(targetWorkspaceID: WorkspaceID("w-born-1")).isEmpty)
    }

    @Test("a profile closed after the card was drawn stops the press before anything is added")
    func closedMeanwhile() async throws {
        let crossing = try await SuggestionCrossingWorld.make("destination-closed")
        try await crossing.open(.initial, crossing.world.akira)
        let card = try await crossing.suggest(.folder(Self.folder))
        let plan = try await crossing.destination(card, chosen: crossing.world.akira).plan
        try await ProfileBridgeSwitch.save(false, profile: crossing.world.akira, to: crossing.store)

        let outcome = await crossing.seams.launch().launch(card.id, as: .newWorkspace, toward: plan, store: crossing.store)

        #expect(outcome == .refused(WorkSuggestionWording.closedMeanwhile))
        #expect(crossing.seams.admitted.isEmpty && crossing.seams.projects.isEmpty)
        #expect(try await crossing.store.workSuggestion(id: card.id)?.state == .pending)
    }

    @Test("a profile deleted after the card was drawn is refused rather than replaced by Unified")
    func deletedMeanwhile() async throws {
        let crossing = try await SuggestionCrossingWorld.make("destination-deleted")
        let gone = try await crossing.store.createProfile(name: "Lumen", colour: "red", symbol: "sun.max").id
        let card = try await crossing.suggest(.folder(Self.folder))
        let plan = try await crossing.destination(card, chosen: gone).plan
        try await crossing.store.deleteProfile(id: gone)

        let outcome = await crossing.seams.launch().launch(card.id, as: .newWorkspace, toward: plan, store: crossing.store)
        let admitted = await WorkSuggestionLaunch.admit(
            Self.folder, filedAs: card.id, active: .initial, into: gone, with: WorkspaceManager(store: crossing.store)
        )

        #expect(outcome == .refused(WorkSuggestionWording.profileGone))
        #expect(admitted == .failure(WorkSuggestionRefusal(WorkSuggestionWording.profileGone)))
        #expect(crossing.seams.admitted.isEmpty)
    }

    @Test("a project that moved after the card was drawn stops the press")
    func movedMeanwhile() async throws {
        let crossing = try await SuggestionCrossingWorld.make("destination-moved")
        let card = try await crossing.suggest(.folder(crossing.world.farProject.path))
        let plan = try await crossing.destination(card).plan
        try await crossing.store.move(repoID: crossing.world.farProject.id, to: .initial)

        let outcome = await crossing.seams.launch().launch(card.id, as: .newWorkspace, toward: plan, store: crossing.store)

        #expect(outcome == .refused(WorkSuggestionWording.destinationChanged))
        #expect(crossing.seams.projects.isEmpty)
    }

    @Test("a folder project that still has to be approved asks before it starts in its own profile")
    func asksThereToo() async throws {
        let crossing = try await SuggestionCrossingWorld.make("destination-asks")
        let card = try await crossing.suggest(.folder(crossing.world.farProject.path))
        let plan = try await crossing.destination(card).plan
        let refusal = WorkSuggestionRefusal(WorkSuggestionWording.setupAsksFirst)
        crossing.seams.admission = .failure(refusal)

        let outcome = await crossing.seams.launch().launch(card.id, as: .newWorkspace, toward: plan, store: crossing.store)

        #expect(outcome == .refused(refusal.sentence))
        #expect(crossing.seams.projects.isEmpty)
    }

    @Test("a project of another profile starts there without being admitted again")
    func startsAProject() async throws {
        let crossing = try await SuggestionCrossingWorld.make("destination-project")
        try await crossing.open(.initial, crossing.world.akira)
        let card = try await crossing.suggest(.project(crossing.world.farProject.id))

        let started = try await crossing.startThere(card)

        #expect(crossing.seams.projects.map(\.id) == [crossing.world.farProject.id])
        #expect(crossing.seams.admitted.isEmpty)
        #expect(started.isLinked)
    }

    @Test("a new folder is filed in the profile the owner chose", .tags(.git, .subprocess))
    func filedWhereChosen() async throws {
        let crossing = try await SuggestionCrossingWorld.make("destination-filed")
        let folder = try await PlainRepository()
        defer { folder.cleanUp() }
        let card = try await crossing.suggest(.folder(folder.path))

        let admitted = await WorkSuggestionLaunch.admit(
            folder.path, filedAs: card.id, active: .initial, into: crossing.world.akira,
            with: WorkspaceManager(store: crossing.store)
        )

        #expect(try admitted.get().profileID == crossing.world.akira)
    }
}
