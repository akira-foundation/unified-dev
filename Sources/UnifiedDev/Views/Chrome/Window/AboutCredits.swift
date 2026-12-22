import AppKit
import Core

@MainActor
enum AboutCredits {
    private static let size = NSFont.smallSystemFontSize
    private static let linksPerRow = 3

    static func text(links: [AboutLink]) -> NSAttributedString {
        let line = NSMutableAttributedString()
        for (index, link) in links.enumerated() {
            if index > 0 {
                let gap = index.isMultiple(of: linksPerRow) ? "\n" : "  \u{00B7}  "
                line.append(NSAttributedString(string: gap, attributes: attributes(link: nil)))
            }
            line.append(NSAttributedString(string: link.title, attributes: attributes(link: link.url)))
        }
        return line
    }

    private static func attributes(link: URL?) -> [NSAttributedString.Key: Any] {
        let style = NSMutableParagraphStyle()
        style.alignment = .center
        var attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: size),
            .paragraphStyle: style,
        ]
        if let link {
            attributes[.link] = link
        } else {
            attributes[.foregroundColor] = NSColor.secondaryLabelColor
        }
        return attributes
    }
}
