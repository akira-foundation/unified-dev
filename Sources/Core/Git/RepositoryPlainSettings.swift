import Foundation

struct RepositoryPlainSettings: Sendable {
    enum Rule: Sendable {
        case anyValue
        case boolean
        case networkAddress
        case remote
        case oneOf(Set<String>)
    }

    static let settings: [String: Rule] = [
        "core.repositoryformatversion": .anyValue, "core.filemode": .anyValue, "core.bare": .anyValue,
        "core.logallrefupdates": .anyValue, "core.ignorecase": .anyValue, "core.precomposeunicode": .anyValue,
        "core.symlinks": .anyValue, "core.untrackedcache": .anyValue, "core.fsmonitor": .boolean,
        "core.sparsecheckout": .anyValue, "core.sparsecheckoutcone": .anyValue,
        "core.autocrlf": .anyValue, "core.eol": .anyValue, "core.safecrlf": .anyValue, "core.quotepath": .anyValue,
        "feature.manyfiles": .anyValue,
        "index.version": .anyValue, "index.skiphash": .anyValue, "index.sparse": .anyValue,
        "init.defaultbranch": .anyValue, "user.name": .anyValue, "user.email": .anyValue,
        "extensions.objectformat": .anyValue, "extensions.worktreeconfig": .anyValue,
        "extensions.relativeworktrees": .anyValue, "extensions.partialclone": .remote,
        "extensions.refstorage": .oneOf(["files", "reftable"]),
        "fetch.prune": .anyValue, "fetch.prunetags": .anyValue,
        "pull.rebase": .anyValue, "pull.ff": .anyValue,
        "push.default": .anyValue, "push.autosetupremote": .anyValue,
        "maintenance.auto": .anyValue, "maintenance.strategy": .anyValue, "gc.auto": .anyValue,
        "remote.pushdefault": .remote,
    ]

    static let namedSettings: [String: [String: Rule]] = [
        "remote": [
            "url": .networkAddress, "pushurl": .networkAddress, "fetch": .anyValue, "tagopt": .anyValue,
            "prune": .anyValue, "prunetags": .anyValue, "promisor": .anyValue, "partialclonefilter": .anyValue,
            "gh-resolved": .anyValue,
        ],
        "branch": [
            "remote": .remote, "pushremote": .remote, "merge": .anyValue, "rebase": .anyValue,
            "description": .anyValue, "gh-merge-base": .anyValue, "vscode-merge-base": .anyValue,
            "unifieddev-base-remote": .remote,
        ],
    ]

    let remotes: Set<Data>

    init(among entries: [RepositoryConfigEntry]) {
        remotes = Set(entries.compactMap { $0.section == "remote" && $0.variable == "url" ? $0.subsection.map { Data($0.utf8) } : nil })
    }

    func covers(_ entry: RepositoryConfigEntry) -> Bool {
        guard let rule = Self.rule(for: entry) else { return false }
        switch rule {
        case .anyValue: return true
        case .boolean: return Self.isBoolean(entry.value)
        case .networkAddress: return entry.value.map(Self.isNetworkAddress) ?? false
        case .remote: return entry.value.map(isRemote) ?? false
        case .oneOf(let accepted): return entry.value.map(accepted.contains) ?? false
        }
    }

    static func rule(for entry: RepositoryConfigEntry) -> Rule? {
        guard let subsection = entry.subsection else { return settings[entry.name.lowercased()] }
        guard subsection.utf8.first != UInt8(ascii: "-") else { return nil }
        return namedSettings[entry.section]?[entry.variable]
    }

    static func isBoolean(_ value: String?) -> Bool {
        guard let value else { return true }
        return ["", "true", "yes", "on", "1", "false", "no", "off", "0"].contains(value.lowercased())
    }

    static func isNetworkAddress(_ address: String) -> Bool {
        let patterns = [
            #"(?i)^(?:https?|ssh|git)://(?!-)(?:[^\s/@]*@)?(?!-)[^\s/@]+(?:/.*)?$"#,
            #"^(?:[A-Za-z0-9_][A-Za-z0-9._-]*@)?[A-Za-z0-9][A-Za-z0-9._-]*:(?!:|//)[^\s-].*$"#,
        ]
        return patterns.contains { address.range(of: $0, options: .regularExpression) != nil }
    }

    private func isRemote(_ name: String) -> Bool {
        name == "." || remotes.contains(Data(name.utf8)) || Self.isNetworkAddress(name)
    }
}
