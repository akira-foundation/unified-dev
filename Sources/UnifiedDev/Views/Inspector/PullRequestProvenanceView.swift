import SwiftUI
import Core

struct PullRequestProvenanceView: View {
    let model: WorkspaceModel

    @State private var provenance: PullRequestProvenance?

    private static let interval: Duration = .seconds(15)

    var body: some View {
        Group {
            if let provenance {
                PullRequestProvenanceForm(provenance: provenance)
            } else {
                LoadingView("Reading the chats")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .task(id: "\(model.workspace.id.rawValue)|\(model.pullRequest?.number ?? 0)") { await poll() }
    }

    private func poll() async {
        provenance = nil
        var ledger = TranscriptToolLedger()
        while !Task.isCancelled {
            guard let pullRequest = model.pullRequest else { return }
            if let reading = await model.readPullRequestProvenance(of: pullRequest, after: ledger) {
                ledger = reading.ledger
                if reading.provenance != provenance { provenance = reading.provenance }
            }
            try? await Task.sleep(for: Self.interval)
        }
    }
}
