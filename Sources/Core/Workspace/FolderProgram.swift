import Foundation

struct FolderProgram: Sendable, Hashable {
    enum Kind: String, Codable, Sendable {
        case setup
        case archive
        case agent
        case file

        var isProjectScript: Bool { self == .setup || self == .archive }
    }

    let kind: Kind
    let name: String
    let contents: Data
    var identity = ""

    var isCompiled: Bool { kind == .file && FileReading.isCompiled(contents) }

    var item: String { ContentDigest.of(kind.rawValue, identity, contents: contents) }

    var title: String {
        switch kind {
        case .setup: "setup script (\(name))"
        case .archive: "archive script (\(name))"
        case .agent: "agent configuration \(name)"
        case .file: "file \(name)"
        }
    }

    static func file(_ kind: Kind, _ path: String, _ contents: Data) -> FolderProgram {
        FolderProgram(kind: kind, name: path, contents: contents, identity: path)
    }

    static func script(_ kind: Kind, in settings: RepoSettings, repo: String) -> FolderProgram? {
        let isSetup = kind == .setup
        let text = isSetup ? settings.setupScript : settings.archiveScript
        let file = settings.scriptFiles[isSetup ? .setup : .archive]
        guard let launch = ScriptLaunch.resolve(text: text, file: file, repo: repo), let text else { return nil }
        let origin = settings.origins[isSetup ? .setupScript : .archiveScript] ?? repo
        let name = file?.path ?? (origin.hasPrefix(repo + "/") ? String(origin.dropFirst(repo.count + 1)) : origin)
        switch launch {
        case .missing: return nil
        case .source: return FolderProgram(kind: kind, name: name, contents: Data(text.utf8), identity: "source")
        case .executable(let path): return FolderProgram(kind: kind, name: name, contents: Data(text.utf8), identity: path)
        }
    }

    static func isTheFolders(_ kind: Kind, in settings: RepoSettings, repo: String) -> Bool {
        let isSetup = kind == .setup
        if let origin = settings.origins[isSetup ? .setupScript : .archiveScript],
           SettingsLoader.repoPaths(repo: repo).contains(origin) { return true }
        guard let file = settings.scriptFiles[isSetup ? .setup : .archive] else { return false }
        return SettingsLoader.resolve(file.path, repo: repo).hasPrefix(repo + "/")
    }
}
