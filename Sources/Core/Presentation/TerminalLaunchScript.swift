import Foundation

public enum TerminalLaunchScript {
    public static func shellCommand(
        directory: String, prefix: [String] = [], executable: String, unquoted: String = "", arguments: [String]
    ) -> String {
        "cd " + shellQuoted(directory) + " && "
            + command(prefix: prefix, executable: executable, unquoted: unquoted, arguments: arguments)
    }

    public static func command(
        prefix: [String] = [], executable: String, unquoted: String = "", arguments: [String]
    ) -> String {
        let named = (prefix + [executable]).map(shellQuoted).joined(separator: " ")
        let head = unquoted.isEmpty ? named : named + " " + unquoted
        return ([head] + arguments.map(shellQuoted)).joined(separator: " ")
    }

    private static func shellQuoted(_ value: String) -> String {
        "'" + value.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }
}
