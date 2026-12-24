import Foundation

enum SettingSecrets {
    struct Shown: Sendable, Equatable {
        let text: String
        let hidesSomething: Bool
    }

    static let placeholder = "<hidden>"

    private static let word = #"[^\s'"`;&|<>()]"#
    private static let value = #"(?<secret>"(?!(?:(?:basic|bearer|token)\s+)?(?:\$\w+|\$\{\w+(?::-)?\})")[^"]*"|'[^']*'|(?!\$\(|\$\w|\$\{)"# + word + "+)"
    private static let secretName =
        #"(?:token(?!s["']?\s*[:=]\s*["']?\d{1,9}\b)|secret|password|passwd|passphrase|(?<!ask)pass|pwd|(?<![A-Za-z])pat(?![A-Za-z])|(?<![A-Za-z])auth(?![A-Za-z])|(?:account|shared|encryption)[_-]?key|api[_-]?key|access[_-]?key|private[_-]?key|oauth|cookie)"#
        + #"(?![A-Za-z0-9_-]{0,40}(?:command|cmd|file|program|helper))"#

    private static let standalone = [
        #"(?i)(?<![a-z0-9+-])(?!ssh://[^/:@\s]*@)[a-z][a-z0-9+-]*://(?<secret>[^/\s'"?#]*)@"#,
        #"(?<![^\s'"=/])(?<secret>[^\s'"/:@=]+:[^\s'"/@]+)@"#,
        #"(?<secret>-----BEGIN[\s\S]*?(?:-----END[^-]*-----|\z))"#,
        #"\b(?<secret>eyJ[A-Za-z0-9_-]{6,}\.[A-Za-z0-9_-]{6,}(?:\.[A-Za-z0-9_-]+)?)"#,
        #"\b(?<secret>(?:gh[pousr]_|github_pat_|glpat-|npm_|sk-|[srp]k_(?:live|test)_|hf_|dop_v1_|xox[abprs]-|AKIA|AIza)[A-Za-z0-9_-]{12,})"#,
        #"\b(?<secret>SG\.[A-Za-z0-9_.-]{12,})"#,
        #"(?i)hooks\.slack\.com/services/(?<secret>[^\s'"]+)"#,
        #"(?i)/webhooks/(?<secret>[^\s'"]+)"#,
        #"(?i)[?&][a-z_-]*(?:key|sig|signature|code|token|secret|password)=(?<secret>[^&\s'"]+)"#,
    ].map(compiled)

    private static let labelled = [
        #"(?i)authorization["']?\s*[:=]\s*(?:(?:basic|bearer|token|digest|negotiate)\s+)?"# + value,
        #"(?i)\bbearer\s+"# + value,
        #"(?i)"# + secretName + #"[A-Za-z0-9_-]{0,40}["']?\s*[:=](?!-\})\s*"# + value,
        #"(?i)--?"# + secretName + #"\s+"# + value,
        #"\b(?<secret>[A-Za-z0-9]{40,}={0,2})(?![A-Za-z0-9])"#,
        #"(?i)\bsshpass\s+-p\s*"# + value,
        #"(?i)(?:(?<!\S)-u\s*|--(?:proxy-)?user[= ]\s*)(?<secret>"[^":]+:[^"]*"|'[^':]+:[^']*'|[^\s'":]+:"# + word + "+)",
        #"(?i)\b(?:mysql|mariadb)[a-z]*\b.{0,200}?\s-p(?<secret>[^\s'"]+)"#,
    ].map(compiled)

    static func hidden(in text: String) -> Shown {
        hiding(labelled + standalone, in: text)
    }

    static func hidden(in value: String, of entry: RepositoryConfigEntry) -> Shown {
        guard !value.isEmpty else { return Shown(text: "", hidesSomething: false) }
        if entry.section == "http", entry.variable == "extraheader" {
            return Shown(text: header(value), hidesSomething: false)
        }
        if isSecret(entry) { return Shown(text: placeholder, hidesSomething: false) }
        return hidden(in: value)
    }

    static func withoutCredentials(_ sentence: String) -> String {
        hiding(standalone, in: sentence).text
    }

    static func isNamedByAddress(_ entry: RepositoryConfigEntry) -> Bool {
        entry.subsection.map(RepositoryPlainSettings.isNetworkAddress) ?? false
    }

    static func isInert(_ entry: RepositoryConfigEntry) -> Bool {
        guard !entry.section.isEmpty else { return false }
        if entry.variable == "url", let value = entry.value { return RepositoryPlainSettings.isNetworkAddress(value) }
        return ["http", "url"].contains(entry.section) || isSecret(entry)
    }

    private static func isSecret(_ entry: RepositoryConfigEntry) -> Bool {
        guard !["", "alias", "pager"].contains(entry.section), !entry.variable.hasSuffix("command") else { return false }
        return entry.variable.range(
            of: #"(?:password|passwd|passphrase|(?<![a-z])pass|smtppass|token|secret|api-?key|cookie|oauth)$"#,
            options: .regularExpression
        ) != nil
    }

    private static func header(_ value: String) -> String {
        guard let name = value.range(of: #"^[A-Za-z0-9-]+:"#, options: .regularExpression) else { return placeholder }
        return "\(value[name]) \(placeholder)"
    }

    private static func hiding(_ patterns: [NSRegularExpression], in text: String) -> Shown {
        var shown = text
        var hidesSomething = false
        for pattern in patterns {
            let matches = pattern.matches(in: shown, range: NSRange(shown.startIndex..., in: shown))
            for match in matches.reversed() {
                guard let secret = Range(match.range(withName: "secret"), in: shown) else { continue }
                guard shown[secret] != placeholder else { continue }
                hidesSomething = true
                shown.replaceSubrange(secret, with: placeholder)
            }
        }
        return Shown(text: shown, hidesSomething: hidesSomething)
    }

    private static func compiled(_ pattern: String) -> NSRegularExpression {
        guard let expression = try? NSRegularExpression(pattern: pattern) else {
            preconditionFailure("a pattern that hides credentials does not compile: \(pattern)")
        }
        return expression
    }
}
