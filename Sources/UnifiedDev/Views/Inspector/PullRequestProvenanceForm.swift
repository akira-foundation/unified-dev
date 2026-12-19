import SwiftUI
import Core

struct PullRequestProvenanceForm: View {
    var provenance: PullRequestProvenance

    private typealias Wording = PullRequestProvenanceWording

    var body: some View {
        Form {
            openerSection
            testsSection
        }
        .formStyle(.grouped)
        .hidesScrollEdgeRule()
    }

    @ViewBuilder
    private var openerSection: some View {
        switch provenance.opener {
        case .agent(let author):
            Section("Opened by") {
                LabeledContent("Agent", value: Wording.agent(author))
                LabeledContent("Model", value: Wording.model(author))
                LabeledContent("Chat", value: author.chatTitle)
                LabeledContent("Workspace", value: author.workspaceName)
                LabeledContent("Opened", value: author.at.formatted(date: .abbreviated, time: .shortened))
            }
        case .notSeenInAnyChat:
            Section {
                LabeledContent("Opened", value: Wording.openedByHand)
            } header: {
                Text("Opened by")
            } footer: {
                Text(Wording.openedByHandFooter)
            }
        }
    }

    private var testsSection: some View {
        Section {
            if provenance.tests.isEmpty {
                Text(Wording.noTests)
                    .foregroundStyle(Palette.textSecondary)
            } else {
                ForEach(provenance.tests) { run in
                    TestRunRow(run: run)
                }
            }
        } header: {
            Text("Tests the agents ran")
        } footer: {
            VStack(alignment: .leading, spacing: Metrics.spacingSmall) {
                if let lastCommitAt = provenance.lastCommitAt {
                    Text("Last commit on the branch: \(lastCommitAt.formatted(date: .abbreviated, time: .shortened))")
                }
                Text(Wording.testsFooter)
            }
        }
    }
}

private struct TestRunRow: View {
    var run: PullRequestProvenance.TestRun

    private typealias Wording = PullRequestProvenanceWording

    var body: some View {
        LabeledContent {
            Image(systemName: Wording.symbol(run.outcome))
                .foregroundStyle(color)
                .accessibilityHidden(true)
        } label: {
            Text(run.command)
                .font(Typo.codeSmall)
                .lineLimit(3)
                .truncationMode(.middle)
                .textSelection(.enabled)
            Text(Wording.outcome(run.outcome))
                .foregroundStyle(color)
            Text(when)
                .foregroundStyle(Wording.isStale(run.freshness) ? Palette.warning : Palette.textSecondary)
            Text(who)
        }
        .accessibilityElement(children: .combine)
    }

    private var when: String {
        "\(run.author.at.formatted(date: .abbreviated, time: .shortened)), \(Wording.freshness(run.freshness))"
    }

    private var who: String {
        let base = "\(Wording.agent(run.author)) in \(run.author.chatTitle)"
        guard let runs = Wording.runs(run.runCount) else { return base }
        return "\(base). \(runs)"
    }

    private var color: Color {
        switch Wording.tone(run.outcome) {
        case .positive: Palette.positive
        case .negative: Palette.negative
        case .caution: Palette.warning
        case .neutral: Palette.textTertiary
        }
    }
}
