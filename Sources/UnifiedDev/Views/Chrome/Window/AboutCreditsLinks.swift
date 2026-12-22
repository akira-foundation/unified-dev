import AppKit
import Core

@MainActor
final class AboutCreditsLinks: NSObject, NSTextViewDelegate {
    static let shared = AboutCreditsLinks()

    @discardableResult
    static func attach() -> NSTextView? {
        let credits = NSApp.windows.lazy.compactMap { $0.contentView.flatMap(creditsView(in:)) }.first
        credits?.delegate = shared
        return credits
    }

    static func creditsView(in view: NSView) -> NSTextView? {
        if let text = view as? NSTextView, leads(text, to: AboutPanel.acknowledgementsLink) { return text }
        return view.subviews.lazy.compactMap(creditsView(in:)).first
    }

    private static func leads(_ text: NSTextView, to url: URL) -> Bool {
        guard let storage = text.textStorage else { return false }
        var found = false
        storage.enumerateAttribute(.link, in: NSRange(location: 0, length: storage.length)) { value, _, stop in
            if (value as? URL) == url {
                found = true
                stop.pointee = true
            }
        }
        return found
    }

    func textView(_ textView: NSTextView, clickedOnLink link: Any, at charIndex: Int) -> Bool {
        guard (link as? URL) == AboutPanel.acknowledgementsLink else { return false }
        AcknowledgementsWindow.show()
        return true
    }
}
