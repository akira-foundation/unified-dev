import Foundation

struct FolderPrograms: Sendable {
    private(set) var programs: [FolderProgram] = []
    private(set) var unreadable: [String] = []

    init(in root: String, scriptsOf project: String, settings: RepoSettings) {
        for issue in settings.issues where issue.entry == .file && SettingsLoader.repoPaths(repo: project).contains(issue.path) {
            unreadable.append("its settings file \((issue.path as NSString).lastPathComponent) could not be read whole")
        }
        for kind in [FolderProgram.Kind.setup, .archive] {
            add(Self.script(kind, in: root, scriptsOf: project, settings: settings))
        }
        let agent = AgentConfigurationFiles.read(in: root)
        programs += agent.programs
        unreadable += agent.unreadable
        add(FolderNamedFiles(namedBy: agent.programs, in: root))
    }

    static func script(
        _ kind: FolderProgram.Kind, in root: String, scriptsOf project: String, settings: RepoSettings
    ) -> (programs: [FolderProgram], unreadable: [String]) {
        guard let script = FolderProgram.script(kind, in: settings, repo: project) else { return ([], []) }
        let places = root == project ? [root] : [root, project]
        let named = places.map { FolderNamedFiles(namedBy: [script], in: $0) }
        let files = named.flatMap(\.programs).reduce(into: [FolderProgram]()) { listed, file in
            if !listed.contains(file) { listed.append(file) }
        }
        let isTheFolders = FolderProgram.isTheFolders(kind, in: settings, repo: project)
        let unreadable = named.flatMap(\.unreadable)
        guard isTheFolders || !files.isEmpty || !unreadable.isEmpty else { return ([], []) }
        return ([script] + files, unreadable)
    }

    private mutating func add(_ found: (programs: [FolderProgram], unreadable: [String])) {
        programs += found.programs.filter { !programs.contains($0) }
        unreadable += found.unreadable
    }

    private mutating func add(_ named: FolderNamedFiles) {
        add((named.programs, named.unreadable))
    }
}
