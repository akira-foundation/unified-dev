import Foundation
import Testing
@testable import Core

@Suite("WorkspaceDefaults")
struct WorkspaceDefaultsTests {
    private let gone = WorkspaceID("gone")
    private let live = WorkspaceID("live")

    private func clean(_ name: String) {
        UserDefaults.standard.removePersistentDomain(forName: name)
    }

    private func tabList(_ workspace: WorkspaceID, ids: [(String, String)], in defaults: UserDefaults) {
        let tabs = ids.map { #"{"id":"\#($0.0)","workspaceID":"\#(workspace)","kind":"\#($0.1)","title":"T"}"# }
        defaults.set(Data("[\(tabs.joined(separator: ","))]".utf8), forKey: TabDefaults.tabListKey(workspace))
    }

    private func strip(_ workspace: WorkspaceID, _ order: [PaneContent], in defaults: UserDefaults) throws {
        defaults.set(try JSONEncoder().encode(order), forKey: TabDefaults.stripKey(workspace))
    }

    private func canvas(_ workspace: WorkspaceID, id: String, in defaults: UserDefaults) {
        let json = #"{"index":0,"tab":{"id":"\#(id)","workspaceID":"\#(workspace)","kind":"canvas","title":"Canvas"}}"#
        defaults.set(Data(json.utf8), forKey: CanvasTabs.storageKey(workspace))
    }

    private func seed(_ workspace: WorkspaceID, prefix: String, in defaults: UserDefaults) throws {
        tabList(workspace, ids: [("\(prefix)-term", "terminal"), ("\(prefix)-web", "browser")], in: defaults)
        canvas(workspace, id: "\(prefix)-canvas", in: defaults)
        try strip(workspace, [.chat(SessionID("\(prefix)-chat")), .tool("\(prefix)-web")], in: defaults)
        defaults.set(Data("x".utf8), forKey: TabDefaults.tabKey("\(prefix)-chat"))
        defaults.set(Data("x".utf8), forKey: TabDefaults.tabKey("\(prefix)-web"))
        defaults.set(Data("x".utf8), forKey: TabDefaults.tabKey("\(prefix)-canvas"))
        defaults.set("v1|a", forKey: TabDefaults.splitKey("\(prefix)-term"))
        defaults.set("terminal", forKey: WorkspaceStartMode.defaultsKey(workspaceID: workspace))
        defaults.set(true, forKey: WorkspaceStartMode.legacyTerminalKey(workspaceID: workspace))
        defaults.set(Data("x".utf8), forKey: TabDefaults.legacyCentrePrefix + workspace.rawValue)
    }

    private func keys(_ name: String) -> [String] {
        Array(DefaultsSnapshot.own(UserDefaults.standard, name: name).keys)
    }

    @Test("forgetting a workspace removes every key it owns, arrangements and splits included")
    func forgetRemovesOwned() throws {
        let (name, defaults) = TestDefaults.make("forget")
        defer { clean(name) }
        try seed(gone, prefix: "g", in: defaults)

        let removed = WorkspaceDefaults.forget(gone, in: defaults)

        #expect(removed == [
            "center.tabs.gone", "center.tabs.gone.canvas", "center.strip.gone", "center.panes.gone",
            "workspace.opensOn.gone", "workspace.opensOnTerminal.gone",
            "center.tab.g-chat", "center.tab.g-web", "center.tab.g-canvas", "terminal.split.g-term",
        ])
        #expect(keys(name).isEmpty)
    }

    @Test("an archived workspace still exists, as an active one does")
    func archivedStillExists() {
        var archived = Workspace(id: gone, repoID: RepoID("r"), name: "a", branch: "a", path: "/a", baseBranch: "main")
        archived.state = .archived
        let active = Workspace(id: live, repoID: RepoID("r"), name: "b", branch: "b", path: "/b", baseBranch: "main")

        #expect(WorkspaceDefaults.existing([archived, active]) == [gone, live])
    }

    @Test("the sweep runs only over this app's own database, and never over an empty one")
    func maySweep() {
        let own = URL(filePath: "/Library/Unified Dev", directoryHint: .isDirectory)
        let rows = [Workspace(id: live, repoID: RepoID("r"), name: "b", branch: "b", path: "/b", baseBranch: "main")]

        #expect(WorkspaceDefaults.maySweep(
            databasePath: "/Library/Unified Dev/unifieddev.sqlite", ownDirectory: own, workspaces: rows
        ))
        #expect(!WorkspaceDefaults.maySweep(
            databasePath: "/tmp/rc/unifieddev.sqlite", ownDirectory: own, workspaces: rows
        ))
        #expect(!WorkspaceDefaults.maySweep(
            databasePath: "/Library/Unified Dev/rc-copy.sqlite", ownDirectory: own, workspaces: rows
        ))
        #expect(!WorkspaceDefaults.maySweep(
            databasePath: "/Library/Unified Dev/unifieddev.sqlite", ownDirectory: own, workspaces: []
        ))
    }

    @Test("forgetting one workspace leaves another workspace and global keys alone")
    func forgetIsScoped() throws {
        let (name, defaults) = TestDefaults.make("scoped")
        defer { clean(name) }
        try seed(gone, prefix: "g", in: defaults)
        try seed(live, prefix: "l", in: defaults)
        defaults.set("large", forKey: "chat.textSize")
        let before = Set(keys(name))

        WorkspaceDefaults.forget(gone, in: defaults)

        let liveKeys = before.filter { !$0.contains("gone") && !$0.contains(".g-") }
        #expect(Set(keys(name)) == liveKeys)
        #expect(liveKeys.contains("chat.textSize"))
        #expect(liveKeys.contains("center.tab.l-chat"))
    }

    @Test("an arrangement rooted in a chat the strip never recorded goes when its session is named")
    func sessionsNameArrangements() {
        let (name, defaults) = TestDefaults.make("sessions")
        defer { clean(name) }
        defaults.set(Data("x".utf8), forKey: TabDefaults.tabKey("unrecorded"))

        #expect(WorkspaceDefaults.owned(by: gone, in: defaults).isEmpty)
        WorkspaceDefaults.forget(gone, sessions: [SessionID("unrecorded")], in: defaults)

        #expect(keys(name).isEmpty)
    }

    @Test("a key names its workspace, and the canvas suffix is not part of the id")
    func owners() {
        #expect(WorkspaceDefaults.owner(ofKey: "center.tabs.w1") == WorkspaceID("w1"))
        #expect(WorkspaceDefaults.owner(ofKey: "center.tabs.w1.canvas") == WorkspaceID("w1"))
        #expect(WorkspaceDefaults.owner(ofKey: "center.strip.w1") == WorkspaceID("w1"))
        #expect(WorkspaceDefaults.owner(ofKey: "center.panes.w1") == WorkspaceID("w1"))
        #expect(WorkspaceDefaults.owner(ofKey: "workspace.opensOn.w1") == WorkspaceID("w1"))
        #expect(WorkspaceDefaults.owner(ofKey: "workspace.opensOnTerminal.w1") == WorkspaceID("w1"))
    }

    @Test("keys that do not name a workspace have no owner", arguments: [
        "center.tab.s1", "terminal.split.t1", "center.tabs.", "chat.textSize", "sidebar.lastWorkspaceID",
        "workspace.naming", "center.stripe.w1",
    ])
    func noOwner(_ key: String) {
        #expect(WorkspaceDefaults.owner(ofKey: key) == nil)
    }

    @Test("the sweep removes what workspaces that no longer exist left behind and nothing else")
    func sweepRemovesTheGone() throws {
        let (name, defaults) = TestDefaults.make("sweep")
        defer { clean(name) }
        try seed(gone, prefix: "g", in: defaults)
        try seed(live, prefix: "l", in: defaults)
        defaults.set("large", forKey: "chat.textSize")
        defaults.set(Data("x".utf8), forKey: TabDefaults.tabKey("orphan"))
        let before = Set(keys(name))

        let swept = WorkspaceDefaults.sweep(keeping: [live], keys: before, in: defaults)

        #expect(swept == [gone])
        #expect(Set(keys(name)) == before.filter { !$0.contains("gone") && !$0.contains(".g-") })
    }

    @Test("the sweep never takes a key a live workspace still claims, even when a gone one names it too")
    func sweepSparesShared() throws {
        let (name, defaults) = TestDefaults.make("shared")
        defer { clean(name) }
        try strip(gone, [.chat(SessionID("moved"))], in: defaults)
        try strip(live, [.chat(SessionID("moved"))], in: defaults)
        defaults.set(Data("x".utf8), forKey: TabDefaults.tabKey("moved"))

        WorkspaceDefaults.sweep(keeping: [live], keys: keys(name), in: defaults)

        #expect(Set(keys(name)) == ["center.strip.live", "center.tab.moved"])
    }

    @Test("a live workspace's canvas key is never read as a gone workspace with a dotted id")
    func sweepSparesLiveCanvas() {
        let (name, defaults) = TestDefaults.make("canvas")
        defer { clean(name) }
        canvas(live, id: "c1", in: defaults)

        let swept = WorkspaceDefaults.sweep(keeping: [live], keys: keys(name), in: defaults)

        #expect(swept.isEmpty)
        #expect(keys(name) == ["center.tabs.live.canvas"])
    }

    @Test("a sweep with every workspace live changes nothing")
    func sweepWithNothingGone() throws {
        let (name, defaults) = TestDefaults.make("allLive")
        defer { clean(name) }
        try seed(live, prefix: "l", in: defaults)
        let before = Set(keys(name))

        #expect(WorkspaceDefaults.sweep(keeping: [live], keys: before, in: defaults).isEmpty)
        #expect(Set(keys(name)) == before)
    }

    @Test("one malformed tab does not keep the splits of the tabs around it")
    func malformedTab() {
        let (name, defaults) = TestDefaults.make("malformed")
        defer { clean(name) }
        let json = #"[{"id":"t1","kind":"terminal"},{"kind":"terminal"},{"id":"t2","kind":"terminal"}]"#
        defaults.set(Data(json.utf8), forKey: TabDefaults.tabListKey(gone))
        defaults.set("v1|a", forKey: TabDefaults.splitKey("t1"))
        defaults.set("v1|a", forKey: TabDefaults.splitKey("t2"))

        WorkspaceDefaults.forget(gone, in: defaults)

        #expect(keys(name).isEmpty)
    }

    @Test("an unreadable tab list is still removed with the workspace that owned it")
    func unreadableTabList() {
        let (name, defaults) = TestDefaults.make("unreadable")
        defer { clean(name) }
        defaults.set(Data("not json".utf8), forKey: TabDefaults.tabListKey(gone))
        defaults.set(Data("not json".utf8), forKey: TabDefaults.stripKey(gone))

        WorkspaceDefaults.sweep(keeping: [], keys: keys(name), in: defaults)

        #expect(keys(name).isEmpty)
    }
}
