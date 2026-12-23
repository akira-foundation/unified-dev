import Foundation

public struct RepositorySetupFinding: Sendable, Hashable {
    public let name: String
    public let value: String
    let isShownWhole: Bool

    init(setting entry: RepositoryConfigEntry) {
        let shownName = SettingSecrets.hidden(in: entry.name)
        let shownValue = SettingSecrets.hidden(in: entry.value ?? "", of: entry)
        name = HiddenText.revealed(shownName.text)
        value = HiddenText.revealed(shownValue.text)
        isShownWhole = (!shownName.hidesSomething || SettingSecrets.isNamedByAddress(entry))
            && (!shownValue.hidesSomething || SettingSecrets.isInert(entry))
    }

    init(hook: RepositoryHooks.Hook) {
        name = HiddenText.revealed("\(hook.name) hook")
        value = HiddenText.revealed(hook.path)
        isShownWhole = true
    }

    public var line: String {
        value.isEmpty ? name : "\(name) = \(value)"
    }
}
