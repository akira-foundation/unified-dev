import AppKit
import Core
import SwiftUI

#if DEBUG
@MainActor
enum PullRequestProvenanceProbe {
    private static let flag = "--pull-request-provenance-probe"

    static var isRequested: Bool { CommandLine.arguments.contains(flag) }

    static func runAndExit() -> Never {
        NSApplication.shared.setActivationPolicy(.prohibited)
        Task { await run() }
        RunLoop.main.run()
        exit(1)
    }

    private static var directory: String {
        ProbeHarness.text(flag, or: NSTemporaryDirectory() + "unifieddev-pull-request-provenance")
    }

    private static let size = CGSize(width: Metrics.inspectorWidth, height: 720)
    private static let lastCommit = Date(timeIntervalSince1970: 1_796_040_000)

    private static func author(_ kind: AgentKind, _ model: String, minutes: Double) -> PullRequestProvenance.Author {
        PullRequestProvenance.Author(
            agentKind: kind, model: model, sessionID: SessionID("probe"), chatTitle: "Show the agent behind a PR",
            workspaceName: "pull-request-provenance", at: lastCommit.addingTimeInterval(minutes * 60)
        )
    }

    private static var scenes: [(String, PullRequestProvenance)] {
        let claude = author(.claudeCode, "claude-opus-5-5", minutes: 12)
        let current = PullRequestProvenance(
            opener: .agent(claude),
            tests: [
                .init(command: "./Tools/test-core.sh PullRequestProvenance", author: author(.claudeCode, "", minutes: 9),
                      outcome: .passed, freshness: .afterLastCommit, runCount: 3),
                .init(command: "make lint", author: author(.claudeCode, "", minutes: 7),
                      outcome: .passed, freshness: .afterLastCommit, runCount: 1),
            ],
            lastCommitAt: lastCommit
        )
        let codex = author(.codex, "gpt-5.5-codex", minutes: 20)
        let stale = PullRequestProvenance(
            opener: .agent(codex),
            tests: [
                .init(command: "swift test --filter DiffParser", author: author(.codex, "", minutes: 5),
                      outcome: .failed, freshness: .afterLastCommit, runCount: 2),
                .init(command: "./Tools/test-core.sh Store 2>&1 | tail -40", author: author(.codex, "", minutes: -30),
                      outcome: .unclear(.exitHidden), freshness: .beforeLastCommit, runCount: 1),
                .init(command: "make test", author: author(.grok, "", minutes: -55),
                      outcome: .passed, freshness: .beforeLastCommit, runCount: 1),
            ],
            lastCommitAt: lastCommit
        )
        let byHand = PullRequestProvenance(opener: .notSeenInAnyChat, tests: [], lastCommitAt: lastCommit)
        return [("agent-current", current), ("agent-stale-failed", stale), ("by-hand", byHand)]
    }

    private static func run() async {
        try? FileManager.default.createDirectory(atPath: directory, withIntermediateDirectories: true)
        var written = 0
        var wanted = 0
        for (name, provenance) in scenes {
            for scheme in [ColorScheme.light, .dark] {
                wanted += 1
                if await shoot(name: name, provenance: provenance, scheme: scheme) { written += 1 }
            }
        }
        FileHandle.standardError.write(Data("wrote \(written) of \(wanted) into \(directory)\n".utf8))
        exit(written == wanted ? 0 : 1)
    }

    private static func shoot(name: String, provenance: PullRequestProvenance, scheme: ColorScheme) async -> Bool {
        let host = NSHostingController(rootView: PullRequestProvenanceForm(provenance: provenance)
            .environment(\.colorScheme, scheme)
            .background(Palette.surface)
            .transaction { $0.disablesAnimations = true }
            .frame(width: size.width, height: size.height))
        host.sizingOptions = []
        let window = NSWindow(
            contentRect: CGRect(origin: .zero, size: size), styleMask: [.borderless], backing: .buffered, defer: false
        )
        window.appearance = NSAppearance(named: scheme == .dark ? .darkAqua : .aqua)
        window.contentViewController = host
        host.view.frame = CGRect(origin: .zero, size: size)
        host.view.layoutSubtreeIfNeeded()
        try? await Task.sleep(for: .milliseconds(400))
        host.view.displayIfNeeded()
        guard let bitmap = host.view.bitmapImageRepForCachingDisplay(in: host.view.bounds) else { return false }
        host.view.cacheDisplay(in: host.view.bounds, to: bitmap)
        guard let png = bitmap.representation(using: .png, properties: [:]) else { return false }
        return (try? png.write(to: URL(filePath: "\(directory)/\(name)-\(scheme).png"))) != nil
    }
}
#endif
