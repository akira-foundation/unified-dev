import Foundation

public enum AgentAccountEnvironment {
    public static let strippedPrefixes = [
        "ANTHROPIC", "CLAUDE", "CODEX", "GEMINI", "GOOGLE_API_KEY", "GOOGLE_GENAI", "GROK", "OPENAI", "XAI",
    ]

    public static let directoryVariables: Set<String> = Set(
        AgentKind.allCases.compactMap(directoryVariable(for:))
    )

    public static let exemptVariables: Set<String> = [
        "CLAUDE_CODE_USE_BEDROCK",
        "CLAUDE_CODE_USE_VERTEX",
        "ANTHROPIC_MODEL",
        "CLAUDE_CODE_MAX_OUTPUT_TOKENS",
        "CLAUDE_CODE_SUBAGENT_MODEL",
    ]

    public static func isStripped(_ name: String) -> Bool {
        guard !directoryVariables.contains(name), !exemptVariables.contains(name) else { return false }
        return strippedPrefixes.contains { name.hasPrefix($0) }
    }

    public static func apply(
        launching provider: AgentKind?,
        as home: AgentAccountHome?,
        to environment: [String: String],
        userHome: URL = FileManager.default.homeDirectoryForCurrentUser
    ) -> [String: String] {
        applied(launching: provider, as: home, to: environment, userHome: userHome).environment
    }

    public static func applied(
        launching provider: AgentKind?,
        as home: AgentAccountHome?,
        to environment: [String: String],
        userHome: URL = FileManager.default.homeDirectoryForCurrentUser
    ) -> (environment: [String: String], stripped: [String]) {
        var result: [String: String] = [:]
        var stripped: [String] = []
        for (name, value) in environment {
            if isStripped(name) {
                stripped.append(name)
                continue
            }
            result[name] = value
        }
        if let provider, let variable = directoryVariable(for: provider) {
            result[variable] = directory(launching: provider, as: home, userHome: userHome)
        }
        return (result, stripped.sorted())
    }

    public static func strippedNotice(_ names: [String]) -> String? {
        guard !names.isEmpty else { return nil }
        return "Unified Dev cleared \(names.joined(separator: ", ")) from this chat's environment, "
            + "because those variables can send the agent to an account other than the one you chose."
    }

    public static func login(
        launching provider: AgentKind?,
        as home: AgentAccountHome?,
        inheriting inherited: [String: String],
        userHome: URL = FileManager.default.homeDirectoryForCurrentUser
    ) -> [String: String] {
        apply(launching: provider, as: home, to: Shell.terminalEnvironment(inheriting: inherited), userHome: userHome)
    }

    public static func codexHome(for home: AgentAccountHome?, inheriting environment: [String: String]) -> String? {
        apply(launching: .codex, as: home, to: environment)["CODEX_HOME"]
    }

    public static func subshell(around command: String) -> String {
        "(" + shellListing + " " + command + ")"
    }

    public static let listingFailure =
        "Unified Dev could not list the variables to clear, so it did not start the agent."

    public static let shellUnsets = "\"$@\""

    static let shellListing: String = {
        let kept = directoryVariables.union(exemptVariables).sorted().joined(separator: " ")
        let matched = strippedPrefixes.sorted().joined(separator: "|")
        let program = "BEGIN{n=split(\"\(kept)\",k,\" \");for(i=1;i<=n;i++)keep[k[i]]=1;"
            + "for(v in ENVIRON)if(!(v in keep)&&v ~ /^(\(matched))/)"
            + "{if(v !~ /^[ -~]+$/)exit 1;s=v;gsub(/\\047/,\"\\047\\\\\\047\\047\",s);printf \"-u \\047%s\\047 \", s}}"
        return "ud_unsets=$(LC_ALL=C /usr/bin/awk '\(program)')"
            + " || { echo '\(listingFailure)' >&2; exit 1; };"
            + " eval \"set -- $ud_unsets\";"
    }()

    public static func reachesTheAgent(_ name: String, in environment: [String: String]) -> Bool {
        !(environment[name] ?? "").isEmpty && !isStripped(name)
    }

    public static func filesDescribeTheSession(_ environment: [String: String]) -> Bool {
        !reachesTheAgent("ANTHROPIC_API_KEY", in: environment)
    }

    public static func shellArguments(
        for home: AgentAccountHome?,
        userHome: URL = FileManager.default.homeDirectoryForCurrentUser
    ) -> [String] {
        guard let home else { return [] }
        return shellArguments(launching: home.provider, as: home, userHome: userHome)
    }

    public static func shellArguments(
        launching provider: AgentKind,
        as home: AgentAccountHome?,
        userHome: URL = FileManager.default.homeDirectoryForCurrentUser
    ) -> [String] {
        guard let variable = directoryVariable(for: provider) else { return [] }
        guard let path = directory(launching: provider, as: home, userHome: userHome) else { return ["-u", variable] }
        return ["\(variable)=\(path)"]
    }

    static func directory(launching provider: AgentKind, as home: AgentAccountHome?, userHome: URL) -> String? {
        guard let home, home.provider == provider, !home.isTheCliOwnDirectory(under: userHome) else { return nil }
        return home.directory.path
    }

    static func directoryVariable(for provider: AgentKind) -> String? {
        switch provider {
        case .claudeCode: "CLAUDE_CONFIG_DIR"
        case .codex: "CODEX_HOME"
        case .grok: "GROK_HOME"
        case .antigravity, .cursor, .openCode: nil
        }
    }
}
