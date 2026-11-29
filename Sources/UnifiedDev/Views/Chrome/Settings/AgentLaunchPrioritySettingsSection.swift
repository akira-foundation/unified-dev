import SwiftUI
import Core

struct AgentLaunchPrioritySettingsSection: View {
    @Environment(AppModel.self) private var app
    @State private var isOn: Bool?
    @State private var failure: String?

    private var choice: Binding<Bool> {
        Binding(get: { isOn ?? true }, set: { value in
            isOn = value
            Task { await store(value ? .background : .normal) }
        })
    }

    var body: some View {
        Section {
            Toggle("Run agents in the background", isOn: choice)
                .disabled(isOn == nil)
            if let failure { Text(failure).foregroundStyle(.red) }
        } footer: {
            Text("Agents and everything they start, builds and tests included, yield the processor to your other apps. Applies to agents started after the change.")
                .settingsFootnote()
        }
        .task { await load() }
    }

    private func load() async {
        isOn = await AgentLaunchPriority.current(in: app.store) == .background
    }

    private func store(_ priority: AgentLaunchPriority) async {
        do {
            try await app.store?.setSetting(AgentLaunchPriority.settingKey, AgentLaunchPriority.storedValue(priority))
            AgentLaunchPriority.choose(priority)
            failure = nil
        } catch {
            failure = error.localizedDescription
            await load()
        }
    }
}
