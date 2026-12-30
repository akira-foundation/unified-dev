import Testing
@testable import Core

@Suite("The git verb an orchestrator's command carries")
struct OrchestratorGitVerbTests {
    private static let optionsApart = [
        "-C x", "-c a.b=c", "--git-dir x", "--work-tree x", "--namespace x", "--super-prefix x", "--config-env a.b=C",
        "--attr-source x", "--shallow-file x",
    ]
    private static let optionsJoined = [
        "--git-dir=x", "--work-tree=x", "--namespace=x", "--super-prefix=x", "--config-env=a.b=C", "--attr-source=x",
        "--exec-path=x", "--list-cmds=main",
    ]
    private static let optionsAlone = [
        "--exec-path", "-p", "--paginate", "-P", "--no-pager", "--no-replace-objects", "--no-lazy-fetch",
        "--no-optional-locks", "--no-advice", "--bare", "--literal-pathspecs", "--glob-pathspecs", "--noglob-pathspecs",
        "--icase-pathspecs",
    ]
    static let options = optionsApart + optionsJoined + optionsAlone

    @Test("every global option leaves the verb in sight of both judges", arguments: options)
    func optionsDoNotHideTheVerb(_ option: String) {
        for verb in OrchestratorShellJudge.gitVerbs {
            #expect(OrchestratorShellJudge.refuses("git \(option) \(verb) y"), "\(verb)")
            #expect(OrchestratorUnaskedJudge.verdict("git \(option) \(verb) y") == .refused, "\(verb)")
        }
        #expect(OrchestratorShellJudge.refuses("git --no-pager \(option) -C x push"))
    }

    @Test("a read behind a global option is not refused, even when what follows is named like a verb", arguments: options)
    func optionsDoNotRefuseAReading(_ option: String) {
        #expect(!OrchestratorShellJudge.refuses("git \(option) log"))
        #expect(!OrchestratorShellJudge.refuses("git \(option) log push"))
        #expect(OrchestratorUnaskedJudge.verdict("git \(option) log") != .refused)
    }

    @Test("a value apart is a value, whatever it says", arguments: optionsApart)
    func aValueNamedLikeAVerbIsNotOne(_ option: String) {
        let flag = option.prefix { $0 != " " }
        #expect(!OrchestratorShellJudge.refuses("git \(flag) push status"))
        #expect(OrchestratorUnaskedJudge.verdict("git \(flag) push status") != .refused)
    }

    @Test("an option the judge newly reads past still stops for the owner")
    func aShallowFileAsks() {
        #expect(OrchestratorUnaskedJudge.verdict("git --shallow-file x log") == .asks)
    }

    @Test("a wrapper, a path or a script does not hide the verb", arguments: [
        "/usr/local/bin/git push", "./git push", "GIT push", "git-push origin", "/usr/libexec/git-core/git-push origin",
        "env -i git push", "env -u A git push", "env -uA git push", "env - A=1 git push", "env -P /usr/bin git push",
        "env --unset A git push", "env --unset=A git push", "env -- git push", "env -S 'git push'", "env -S'git push'",
        "env --split-string='git push'", "env -S '-i git' push", "sudo -u me git push", "sudo -nu me A=1 git push",
        "sudo --user=me git push", "command -p git push", "exec -a x git push", "time -p git push", "nice -n 5 git push",
        "nice -5 git push", "timeout -s KILL 5 git push", "timeout 5 env -i git push", "caffeinate -t 5 git push",
        "stdbuf -oL git push", "xargs -n 1 git push", "xargs -I{} git push {}", "arch -arm64 git push", "arch -arm64e git push", "arch -e A=1 git push",
        "arch -arch arm64 git push", "xcrun --sdk macosx git push", "script -q /dev/null git push", "noglob git push",
        "repeat 2 git push", "rtk git push", "bash -c -- 'git push'", "bash -c -o pipefail 'git push'",
        "bash -o pipefail -c 'git push'", "ksh -c 'git push'", "fish --command='git push'", "fish --command 'git push'",
        "eval git push", "eval 'git push'", "trap 'git push' EXIT", "find . -name x -exec git push \\;",
        "git $'push'", "$'git' push", "git pu\\sh", "git 'pu'sh",
        "eval -- git push", "trap -- 'git push' EXIT", "bash -ceuo pipefail 'git push'", "flock /tmp/l -c 'git push'",
        "</dev/null git push", "< notes.txt git push", "doas -u me git push", "nohup git push", "builtin git push", "gtimeout 5 git push",
        "ionice -c 2 git push", "flock -w 5 /tmp/l git push", "lockf -t 5 /tmp/l git push", "setsid git push", "unbuffer git push",
        "chronic git push", "coproc git push", "nocorrect git push", "env --argv0 x git push",
    ])
    func wrappersDoNotHideTheVerb(_ command: String) {
        #expect(OrchestratorShellJudge.refuses(command))
    }

    @Test("every script a shell may be handed is read", arguments: [
        "bash -c 'git commit -m x' --command=ls", "zsh -c 'git commit -m x' --command=ls", "sh -c 'git commit -m x' --command=ls",
        "bash --command=ls -c 'git push'", "bash --command ls -c 'git push'", "fish -c '-x; git commit'", "fish -c ls -c 'git push'",
        "fish --command=ls --command='git push'", "fish -c ls --command='git push'", "bash -c +x 'git push'",
        "bash -c -O extglob 'git push'", "zsh -c --login 'git push'", "bash -c -x 'git push' -c",
        "bash -c -- '-x; git push'",
    ])
    func everyScriptIsRead(_ command: String) {
        #expect(OrchestratorShellJudge.refuses(command))
    }

    @Test("a verb inside a compound or a substitution is found", arguments: [
        "if true; then git push; fi", "for x in a; do git push; done", "while git push; do ls; done", "! git push",
        "if true; then ls; else git push; fi", "f() { git push; }; f", "echo \"$(git push)\"", "echo \"`git push`\"",
        "echo \"a $(echo \"$(git --git-dir x push)\")\"", "A=$(git push)",
    ])
    func compoundsDoNotHideTheVerb(_ command: String) {
        #expect(OrchestratorShellJudge.refuses(command))
    }

    @Test("an alias written on the command line is read as what it stands for", arguments: [
        "git -c alias.x=push x", "git -c ALIAS.x=push X origin", "git -c alias.x.command=push x",
        "git -c 'alias.x=-C y push' x", "git -c 'alias.x=\"push\" origin' x", "git -c alias.x=push -c alias.y=x y",
        "git -c 'alias.x=!git push' x", "git -c 'alias.x=!f() { git push; }; f' x", "git -c 'alias.x=!git' x push",
        "git -c alias.x=log -c alias.x=push x", "A=push git --config-env=alias.x=A x", "A=push git --config-env alias.x=A x",
        "env A=push git --config-env=alias.x=A x", "git -c alias.x=x x",
        "GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=alias.x GIT_CONFIG_VALUE_0=push git x",
        "git submodule foreach 'git push'", "git submodule foreach --recursive git push",
        "git submodule foreach 'git push' origin", "git bisect run git push",
        "git bisect run sh -c 'git push'", "git-submodule foreach git push",
        "GIT_CONFIG_COUNT=2 GIT_CONFIG_KEY_0=alias.x GIT_CONFIG_VALUE_0=log GIT_CONFIG_KEY_1=alias.x GIT_CONFIG_VALUE_1=push git x",
        "GIT_CONFIG_KEY_9=alias.x GIT_CONFIG_VALUE_9=log GIT_CONFIG_KEY_10=alias.x GIT_CONFIG_VALUE_10=push git x",
        "GIT_CONFIG_PARAMETERS=\"'alias.x=push'\" git x", "GIT_CONFIG_PARAMETERS=\"'alias.x'='push'\" git x",
        "GIT_CONFIG_KEY_0=alias.x GIT_CONFIG_VALUE_0=push sh -c 'git x'", "git -c alias.y=push -c 'alias.x=!git y' x",
        "git -c alias.y=push submodule foreach 'git y'",
        "git -c alias.y=push -c 'alias.x=!GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=a.b GIT_CONFIG_VALUE_0=c git y' x",
    ])
    func aliasesAreRead(_ command: String) {
        #expect(OrchestratorShellJudge.refuses(command))
    }

    @Test("what does not change the repository is not refused", arguments: [
        "git", "git -C", "git --git-dir", "git -c alias.x=log x", "git -c alias.x=push status", "git -c alias.log=push log",
        "git -c 'alias.x=!git log' x", "git -c alias.x=push y", "git --config-env=alias.x=A x", "git log push",
        "git log --grep commit", "git show HEAD:push", "git help push", "git submodule status", "git submodule foreach 'git log'",
        "git bisect run make", "env -u git push", "env git log", "sudo -u git push", "command -v git", "xargs grep 'git push'",
        "env grep git push", "find . -name git -exec grep push {} +", "echo git push", "echo 'git push'", "echo '$(git push)'",
        "grep -rn 'git push' docs", "rg \"git push\"", "bash -c 'git log'", "bash script.sh", "eval git log", "time git status",
        "sh -c 'grep \"$@\"' _ -c 'git push' README.md", "bash -c 'grep \"$@\"' _ -rc 'git push' docs",
        "bash -c 'git log' --command=ls", "bash --command=ls -c 'git log'", "bash -c -o pipefail 'git log'",
        "if git diff --quiet; then echo push; fi", "git $VERB", "env", "sudo", "timeout 5", "env -S", "find . -exec",
        "GIT_CONFIG_KEY_0=alias.x GIT_CONFIG_VALUE_0=push GIT_CONFIG_KEY_1=alias.x GIT_CONFIG_VALUE_1=log git x",
        "command -v git push", "command -V git push", "git submodule foreach git grep 'x; git push'",
        "git bisect run grep 'x; git push' file", "git -c 'alias.g=!git grep' g 'x; git push'", "cat < notes.txt",
        "gh issue comment 1 --body \"$(cat <<'EOF'\ngit push\nEOF\n)\"", "gh pr view 1 --jq '.x' # push",
    ])
    func readingsAreNotRefused(_ command: String) {
        #expect(!OrchestratorShellJudge.refuses(command))
    }

    @Test("nesting past what the judge follows is refused rather than let through")
    func deepNestingIsRefused() {
        let wrapped = String(repeating: "env ", count: 40)
        #expect(OrchestratorShellJudge.refuses(wrapped + "git push"))
        #expect(!OrchestratorShellJudge.refuses("env env env git log"))
    }

    private static let repeatedSplits: String = "env " + String(repeating: "-S ", count: 20_000) + "git log"
    private static let repeatedForeach: String =
        String(repeating: "git submodule foreach ", count: 15) + "git log " + String(repeating: "x", count: 10_000)
    private static let repeatedEval: String =
        String(repeating: "eval ", count: 15) + String(repeating: "eval ls;", count: 2_000)
    private static let evalOfALongWord: String =
        "find " + String(repeating: "-exec eval ", count: 1_600) + String(repeating: "x", count: 100_000)
    private static let repeatedScripts: String = "fish " + String(repeating: "-c ", count: 20_000) + "'git log'"
    private static let repeatedFind: String = String(repeating: "find -exec ", count: 2_000) + "git log"

    @Test(
        "a command written to be costly to read is answered at once", .timeLimit(.minutes(1)),
        arguments: [repeatedSplits, repeatedForeach, repeatedEval, repeatedFind, repeatedScripts, evalOfALongWord]
    )
    func costlyCommandsAreBounded(_ command: String) {
        let started = ContinuousClock.now
        _ = OrchestratorShellJudge.refuses(command)
        #expect(ContinuousClock.now - started < .seconds(20))
    }

    @Test("a long command that only reads is not refused for its length")
    func lengthAloneIsNotRefused() {
        let lines = (0..<1_000).map { "env git log -\($0)" }.joined(separator: "\n")
        #expect(!OrchestratorShellJudge.refuses(lines))
        #expect(!OrchestratorShellJudge.refuses("bash -c '\(lines)'"))
    }

    @Test("a dollar before a double quote is still taken for an expansion, since zsh keeps it in the name")
    func aDollarBeforeADoubleQuoteStays() {
        #expect(OrchestratorShellParser.parse("cat $\"x\"").clauses == [["cat", "$x"]])
        #expect(OrchestratorShellParser.parse("cat $'x'").clauses == [["cat", "x"]])
        #expect(OrchestratorUnaskedJudge.verdict("cat $'x'") == .asks)
    }
}
