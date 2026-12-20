import SwiftUI
import Core

struct AgentLaunchPrioritySettingsSection: View {
    @Environment(AppModel.self) private var app
    @State private var isOn: Bool?
    @State private var failure: String?
    @State private var saving: Task<Void, Never>?

    private var choice: Binding<Bool> {
        Binding(get: { isOn ?? false }, set: { value in
            isOn = value
            let previous = saving
            saving = Task {
                await previous?.value
                await store(value ? .background : .normal)
            }
        })
    }

    var body: some View {
        Section {
            Toggle(AgentLaunchPriority.settingTitle, isOn: choice)
                .disabled(isOn == nil)
            if let failure { Text(failure).foregroundStyle(.red) }
        } footer: {
            Text(AgentLaunchPriority.settingFooter)
                .settingsFootnote()
        }
        .task { await load() }
    }

    private func load() async {
        isOn = await AgentLaunchPriority.current(in: app.store) == .background
    }

    private func store(_ priority: AgentLaunchPriority) async {
        guard let store = app.store else {
            failure = "Settings are not open yet."
            await load()
            return
        }
        do {
            try await store.setSetting(AgentLaunchPriority.settingKey, AgentLaunchPriority.storedValue(priority))
            AgentLaunchPriority.choose(priority)
            failure = nil
        } catch {
            failure = error.localizedDescription
            await load()
        }
    }
}
