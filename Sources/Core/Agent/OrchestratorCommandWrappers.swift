import Foundation

enum OrchestratorCommandWrappers {
    private static let optionsTakingAWord: [String: Set<String>] = [
        "env": ["-P", "-S", "-C", "-a", "--chdir", "--split-string", "--argv0"],
        "sudo": [
            "-u", "-g", "-p", "-C", "-c", "-D", "-R", "-r", "-t", "-T", "-h", "-U", "--user", "--group", "--prompt",
            "--close-from", "--login-class", "--chdir", "--chroot", "--role", "--type", "--command-timeout", "--host",
            "--other-user",
        ],
        "doas": ["-u", "-C", "-a"],
        "exec": ["-a"],
        "time": ["-o", "-f", "--output", "--format"],
        "ionice": ["-c", "-n", "-p", "-P", "-u", "--class", "--classdata"],
        "caffeinate": ["-t", "-w"],
        "script": ["-t", "-T"],
        "flock": ["-w", "-E", "--timeout", "--conflict-exit-code"],
        "lockf": ["-t"],
        "arch": ["-arch", "-d", "-e"],
        "setsid": [],
        "unbuffer": [],
        "chronic": [],
        "xcrun": ["-sdk", "--sdk", "-toolchain", "--toolchain"],
        "xargs": ["-I", "-J", "-R", "-S", "-a", "--arg-file"],
        "repeat": [],
        "coproc": [],
        "-": [],
        "rtk": [],
    ]
    private static let wrappersWithAnOperand: Set<String> = ["timeout", "gtimeout", "script", "flock", "lockf", "repeat"]
    private static let wrappersWithoutClusters: Set<String> = ["arch", "xcrun"]
    private static let optionsHoldingACommand: Set<String> = ["-S", "--split-string"]

    static func command(of wrapper: String, _ arguments: [String]) -> [String]? {
        let shared = OrchestratorUnaskedWrappers.optionsTakingAValue(of: wrapper)
        let own = optionsTakingAWord[wrapper]
        guard shared != nil || own != nil else { return nil }
        let known = (shared ?? []).union(own ?? [])
        var rest = arguments[...]
        while let word = rest.first, word.hasPrefix("-") {
            rest = rest.dropFirst()
            if word == "--" { break }
            if wrapper == "command", OrchestratorUnaskedPrograms.hasShortFlag(word, in: "vV") { return nil }
            guard let option = option(in: word, known, clustered: !wrappersWithoutClusters.contains(wrapper)) else { continue }
            let value = option.attached ?? rest.first ?? ""
            if option.attached == nil { rest = rest.dropFirst() }
            if wrapper == "env", optionsHoldingACommand.contains(option.name) {
                rest = (Array(OrchestratorShellParser.parse(value).clauses.joined()) + rest)[...]
            }
        }
        guard wrappersWithAnOperand.contains(wrapper) else { return Array(rest) }
        let wrapped = Array(rest.dropFirst())
        return wrapped.first == "-c" ? ["sh"] + wrapped : wrapped
    }

    private static func option(
        in word: String, _ known: Set<String>, clustered: Bool
    ) -> (name: String, attached: String?)? {
        let name = String(word.prefix { $0 != "=" })
        if known.contains(name) { return (name, name == word ? nil : String(word.dropFirst(name.count + 1))) }
        guard clustered, !word.hasPrefix("--"),
              let letter = word.dropFirst().firstIndex(where: { known.contains("-\($0)") }) else {
            return nil
        }
        let attached = word[word.index(after: letter)...]
        return ("-\(word[letter])", attached.isEmpty ? nil : String(attached))
    }
}
