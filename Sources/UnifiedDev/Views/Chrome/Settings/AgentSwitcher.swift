import SwiftUI
import Core

struct AgentSwitcher: View {
    @Binding var selection: AgentKind
    let state: (AgentKind) -> String

    var body: some View {
        EqualSegments(
            accessibilityLabel: "Agent",
            segments: AgentKind.allCases.map { kind in
                .init(
                    value: kind, title: kind.label,
                    help: "\(kind.label): \(state(kind))", accessibilityValue: state(kind)
                )
            },
            selection: $selection
        )
    }
}
