import Foundation

public struct RepositorySetupFinding: Sendable, Hashable {
    public let name: String
    public let value: String
    public let isProjectScript: Bool
    public private(set) var place: String?
    let isShownWhole: Bool
    let item: String
    let length: Int

    init(setting entry: RepositoryConfigEntry, in place: String? = nil) {
        let shownName = SettingSecrets.hidden(in: entry.name)
        let shownValue = SettingSecrets.hidden(in: entry.value ?? "", of: entry)
        name = HiddenText.revealed(shownName.text)
        value = HiddenText.revealed(shownValue.text)
        isShownWhole = (!shownName.hidesSomething || SettingSecrets.isNamedByAddress(entry))
            && (!shownValue.hidesSomething || SettingSecrets.isInert(entry))
        isProjectScript = false
        item = ContentDigest.of("setting", place ?? "", contents: entry.record)
        length = entry.record.count
        self.place = place.map(HiddenText.revealed)
    }

    init(hook: RepositoryHooks.Hook, in place: String? = nil) {
        name = HiddenText.revealed("\(hook.name) hook")
        let isCompiled = FileReading.isCompiled(hook.contents)
        let shown = SettingSecrets.hidden(in: isCompiled ? "" : String(decoding: hook.contents, as: UTF8.self))
        value = HiddenText.revealed(hook.path) + (isCompiled
            ? ", a compiled program, SHA-256 \(ContentDigest.plain(hook.contents))"
            : shown.text.isEmpty ? "" : "\n" + HiddenText.revealedLines(shown.text))
        isShownWhole = !shown.hidesSomething
        isProjectScript = false
        item = ContentDigest.of("hook", place ?? "", hook.name, contents: hook.contents)
        length = isCompiled ? 0 : hook.contents.count
        lines = isCompiled ? 0 : hook.contents.count { $0 == UInt8(ascii: "\n") }
        self.place = place.map(HiddenText.revealed)
    }

    init(program: FolderProgram) {
        let isCompiled = program.isCompiled
        let shown = SettingSecrets.hidden(in: isCompiled
            ? "a compiled program of \(program.contents.count) bytes" : String(decoding: program.contents, as: UTF8.self))
        name = HiddenText.revealed(program.title)
        value = isCompiled
            ? "\(shown.text), SHA-256 \(ContentDigest.plain(program.contents))" : HiddenText.revealedLines(shown.text)
        isShownWhole = !shown.hidesSomething
        isProjectScript = program.kind.isProjectScript
        item = program.item
        length = isCompiled ? value.count : program.contents.count
        lines = isCompiled ? 0 : program.contents.count { $0 == UInt8(ascii: "\n") }
        isBlock = !isCompiled
    }

    private(set) var lines = 0
    private var isBlock = false

    func placed(in place: String) -> RepositorySetupFinding {
        var moved = self
        moved.place = [place, self.place].compactMap(\.self).joined(separator: ", ")
        return moved
    }

    public var line: String {
        let title = place.map { "\($0): \(name)" } ?? name
        guard !value.isEmpty else { return title }
        return isBlock ? "\(title):\n\(value)" : "\(title) = \(value)"
    }
}
