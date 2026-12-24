import SwiftUI
import Core

struct WorkSuggestionApprovalLine: View {
    var ask: PermissionAsk
    var sessionID: SessionID

    @Environment(AppModel.self) private var app

    @State private var line: String?

    var body: some View {
        Group {
            if let line {
                Text(line)
                    .font(Typo.label)
                    .foregroundStyle(Palette.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .task(id: ask.requestID) {
            guard let store = app.store else { return }
            line = await WorkSuggestionLink.approvalLine(
                for: ask.toolName, input: ask.input, from: sessionID, store: store
            )
        }
    }
}
