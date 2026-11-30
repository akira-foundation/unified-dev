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
        while !Task.isCancelled {
            guard let number = model.pullRequest?.number else { return }
            if let read = await model.readPullRequestProvenance(number: number), read != provenance {
                provenance = read
            }
            try? await Task.sleep(for: Self.interval)
        }
    }
}
