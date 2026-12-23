import Foundation
import Testing
@testable import Core

@Suite("Credentials in a repository's own settings")
struct SettingSecretsTests {
    private static let secret = "hunter2hunter2"

    private func finding(_ name: String, _ value: String) -> RepositorySetupFinding {
        RepositorySetupFinding(setting: RepositoryConfigEntry(name: name, value: value))
    }

    @Test("a credential is hidden wherever it sits, in the value or in the name", arguments: [
        ("http.extraheader", "Authorization: Basic \(secret)"),
        ("http.https://github.com/.extraheader", "X-Key: \(secret)"),
        ("http.https://octo:\(secret)@github.com/.sslverify", "false"),
        ("url.https://\(secret)@github.com/.insteadof", "https://github.com/"),
        ("remote.origin.uploadpack", "fetch https://octo:\(secret)@example.com/x"),
        ("http.proxy", "octo:\(secret)@proxy.example.com:8080"),
        ("github.token", secret), ("sendemail.smtppass", secret), ("credential.password", secret),
        ("credential.helper", "!f() { echo username=octo; echo password=\(secret); }; f"),
        ("credential.helper", "!f() { echo \"password=\(secret)\"; }; f"),
        ("core.sshcommand", "env API_TOKEN=\(secret) ssh"), ("core.sshcommand", "sshpass -p \(secret) ssh"),
        ("alias.sync", "!curl -u octo:\(secret) https://example.com"),
        ("alias.sync", "!curl -H 'PRIVATE-TOKEN: \(secret)' https://example.com"),
        ("alias.sync", "!curl -H \"Authorization: Bearer \(secret)\" https://example.com"),
        ("alias.sync", "!curl -u 'octo:\(secret)' https://example.com"), ("alias.sync", "!mysql -u octo -p\(secret)"),
        ("alias.sync", "!PGPASS=\(secret) psql"), ("alias.sync", "!GH_PAT=\(secret) gh"),
        ("alias.sync", "!x --pwd \(secret)"), ("alias.sync", "!x sk_live_\(secret)"),
        ("alias.sync", "!curl https://hooks.slack.com/services/T0/B0/\(secret)"),
        ("alias.sync", "!curl https://example.com/?access_token=\(secret)"),
    ])
    func hides(name: String, value: String) {
        let shown = finding(name, value)

        #expect(!shown.line.contains(Self.secret), "\(shown.line)")
        #expect(shown.line.contains(SettingSecrets.placeholder))
    }

    @Test("what a setting runs is never hidden", arguments: [
        ("core.sshcommand", "ssh -i /tmp/key -o ProxyCommand=evil"), ("core.askpass", "/tmp/evil.sh"),
        ("alias.token", "!sh /tmp/evil.sh"), ("alias.x", "!GIT_ASKPASS=/tmp/evil.sh git fetch"),
        ("credential.helper", "!f() { echo password=$(evil); }; f"), ("credential.helper", "!echo password=$TOKEN"),
        ("alias.push", "!git push -u origin main"), ("url.ssh://git@github.com/.insteadof", "https://github.com/"),
        ("alias.x", "!tool --password-command=evil"), ("alias.x", "!PATH=/tmp/evil git author=x"),
    ])
    func keepsCommands(name: String, value: String) {
        #expect(finding(name, value).line == "\(name) = \(value)")
    }

    @Test("a value git can run is never offered with a part of it hidden", arguments: [
        "/bin/sh -u /tmp/a:evil.sh", "/tmp/\(String(repeating: "a1", count: 20))", "sh --token evil.sh",
        "env token=/tmp/evil sh -c '\"$token\"'", "x token='a;evil'", "x https://$(evil)@example.com",
        "sshpass -p hunter2 ssh",
    ])
    func refusesADisguise(value: String) {
        #expect(!finding("core.sshcommand", value).isShownWhole)
        #expect(!finding("core.fsmonitor", value).isShownWhole)
    }

    @Test("a name with a part hidden is whole only when it names an address on the network")
    func refusesADisguisedName() {
        #expect(!finding("url.ext::sh /tmp/x/token=evil.sh .insteadof", "https://example.com/").isShownWhole)
        #expect(!finding("url./tmp/token=evil.insteadof", "https://example.com/").isShownWhole)
        #expect(!finding("alias.token=evil", "status").isShownWhole)
        #expect(!finding(".git/remotes/token", "URL: /tmp/evil password=x").isShownWhole)
        #expect(finding(".git/remotes/token", "URL: /tmp/evil").value == "URL: /tmp/evil")
    }

    @Test("a hidden part of a setting git never runs does not stand in the way", arguments: [
        ("http.extraheader", "Authorization: Basic abc"), ("http.proxy", "octo:hunter2@proxy.example.com"),
        ("submodule.vendor.url", "https://octo@example.com/octo/vendor.git"), ("github.token", "hunter2"), ("url.https://hunter2@github.com/.insteadof", "https://github.com/"),
    ])
    func inertSettings(name: String, value: String) {
        #expect(finding(name, value).isShownWhole)
    }

    @Test("the longest value that can be asked about is read at once", .timeLimit(.minutes(1)), arguments: [
        "token", "-eyJaaaaaa", "mysql ", "a://", "pass-", "bearer ", "x:",
    ])
    func longValues(piece: String) {
        let value = String(repeating: piece, count: RepositorySetupQuestion.mostCharacters / piece.count)

        #expect(!finding("alias.x", value).line.isEmpty)
    }

    @Test("a sentence keeps its words and loses only the credential")
    func sentences() {
        let sentence = "fatal: unable to access 'https://octo:\(Self.secret)@example.com/x.git': token expired"

        #expect(SettingSecrets.withoutCredentials(sentence)
            == "fatal: unable to access 'https://<hidden>@example.com/x.git': token expired")
    }

    @Test("characters that hide or reorder text are written out")
    func revealsHiddenCharacters() {
        #expect(finding("alias.x", "a\nb\u{202E}c\u{200B}d\u{A0}e").value == "a\\nb\\u{202E}c\\u{200B}d\\u{A0}e")
        #expect(finding("alias.x", "caf\u{E9} \u{1F40B}").value == "caf\u{E9} \u{1F40B}")
    }
}
