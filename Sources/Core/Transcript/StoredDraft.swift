import Foundation

public enum StoredDraft {
    public static func settled(_ stored: String, over before: String = "", typed: String) -> String {
        let kept = PendingMessageEdit.draftIsAbandoned(typed) ? "" : typed
        if kept == before { return stored }
        if stored == before || stored == kept { return kept }
        let unseen = stored.hasPrefix(before) ? stored.dropFirst(before.count) : stored[...]
        let arrived = String(unseen.drop(while: \.isNewline))
        guard !kept.isEmpty else { return arrived }
        guard !arrived.isEmpty else { return kept }
        return kept + (kept.last?.isNewline == true ? "\n" : "\n\n") + arrived
    }
}
