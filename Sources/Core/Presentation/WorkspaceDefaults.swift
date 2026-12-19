import Foundation

public enum WorkspaceDefaults {
    private struct Tab: Decodable {
        var tab: String

        private enum CodingKeys: String, CodingKey {
            case tab = "id"
        }
    }

    private struct CanvasEntry: Decodable {
        var tab: Tab
    }

    private static let canvasSuffix = ".canvas"

    private static let ownerPrefixes = [
        TabDefaults.tabListPrefix,
        TabDefaults.stripPrefix,
        TabDefaults.legacyCentrePrefix,
        WorkspaceStartMode.defaultsPrefix,
        WorkspaceStartMode.legacyTerminalPrefix,
    ]

    public static func named(_ workspaceID: WorkspaceID) -> Set<String> {
        [
            TabDefaults.tabListKey(workspaceID),
            CanvasTabs.storageKey(workspaceID),
            TabDefaults.stripKey(workspaceID),
            TabDefaults.legacyCentrePrefix + workspaceID.rawValue,
            WorkspaceStartMode.defaultsKey(workspaceID: workspaceID),
            WorkspaceStartMode.legacyTerminalKey(workspaceID: workspaceID),
        ]
    }

    public static func owned(
        by workspaceID: WorkspaceID, sessions: some Sequence<SessionID> = [SessionID](), in defaults: UserDefaults
    ) -> Set<String> {
        let tabs = tabList(of: workspaceID, in: defaults)
        var roots = Set(sessions.map(\.rawValue))
        roots.formUnion(tabs.map(\.tab))
        roots.formUnion(stripOrder(of: workspaceID, in: defaults).map(\.id))

        var keys = named(workspaceID)
        keys.formUnion(roots.map(TabDefaults.tabKey))
        let terminals = TerminalPaneCensus.terminalTabs(of: workspaceID, in: defaults) ?? []
        keys.formUnion(terminals.map(TabDefaults.splitKey))
        return keys.filter { defaults.object(forKey: $0) != nil }
    }

    @discardableResult
    public static func forget(
        _ workspaceID: WorkspaceID, sessions: some Sequence<SessionID> = [SessionID](), in defaults: UserDefaults
    ) -> Set<String> {
        let keys = owned(by: workspaceID, sessions: sessions, in: defaults)
        for key in keys { defaults.removeObject(forKey: key) }
        return keys
    }

    public static func owner(ofKey key: String) -> WorkspaceID? {
        guard let prefix = ownerPrefixes.first(where: key.hasPrefix) else { return nil }
        var rest = String(key.dropFirst(prefix.count))
        if prefix == TabDefaults.tabListPrefix, rest.hasSuffix(canvasSuffix) {
            rest = String(rest.dropLast(canvasSuffix.count))
        }
        return rest.isEmpty ? nil : WorkspaceID(rest)
    }

    public static func live(_ workspaces: [Workspace]) -> Set<WorkspaceID> {
        Set(workspaces.filter { $0.state == .active }.map(\.id))
    }

    public static func maySweep(databasePath: String, ownDirectory: URL, workspaces: [Workspace]) -> Bool {
        guard !workspaces.isEmpty else { return false }
        let directory = URL(filePath: databasePath).deletingLastPathComponent().standardizedFileURL
        return directory.path == ownDirectory.standardizedFileURL.path
    }

    @discardableResult
    public static func sweep(
        keeping live: Set<WorkspaceID>, keys: some Sequence<String>, in defaults: UserDefaults
    ) -> Set<WorkspaceID> {
        let gone = Set(keys.compactMap(owner(ofKey:))).subtracting(live)
        guard !gone.isEmpty else { return [] }

        let kept = live.reduce(into: Set<String>()) { $0.formUnion(owned(by: $1, in: defaults)) }
        let doomed = gone.reduce(into: Set<String>()) { $0.formUnion(owned(by: $1, in: defaults)) }
        for key in doomed.subtracting(kept) { defaults.removeObject(forKey: key) }
        return gone
    }

    private static func tabList(of workspaceID: WorkspaceID, in defaults: UserDefaults) -> [Tab] {
        var tabs = defaults.data(forKey: TabDefaults.tabListKey(workspaceID))
            .flatMap { LossyList.decode(Tab.self, from: $0) } ?? []
        if let data = defaults.data(forKey: CanvasTabs.storageKey(workspaceID)),
           let canvas = try? JSONDecoder().decode(CanvasEntry.self, from: data) {
            tabs.append(canvas.tab)
        }
        return tabs
    }

    private static func stripOrder(of workspaceID: WorkspaceID, in defaults: UserDefaults) -> [PaneContent] {
        guard let data = defaults.data(forKey: TabDefaults.stripKey(workspaceID)) else { return [] }
        return (try? JSONDecoder().decode([PaneContent].self, from: data)) ?? []
    }
}
