import AppKit
import Core

@MainActor
enum AboutCredits {
    private static let size = NSFont.smallSystemFontSize
    private static let linksPerRow = 2

    static func text(links: [AboutLink], thanked: [Acknowledgement]) -> NSAttributedString {
        let text = NSMutableAttributedString()
        text.append(linkLine(links))
        guard !thanked.isEmpty else { return text }
        text.append(plain("\n\n"))
        text.append(styled(AboutPanel.acknowledgementsTitle + "\n", font: .boldSystemFont(ofSize: size), centred: true))
        for package in thanked {
            text.append(heading(package))
            if let licence = package.licence {
                text.append(styled(licence + "\n", font: .systemFont(ofSize: size - 1), colour: .secondaryLabelColor))
            }
        }
        return text
    }

    private static func linkLine(_ links: [AboutLink]) -> NSAttributedString {
        let line = NSMutableAttributedString()
        for (index, link) in links.enumerated() {
            if index > 0 {
                let gap = index.isMultiple(of: linksPerRow) ? "\n" : "  ·  "
                line.append(styled(gap, font: .systemFont(ofSize: size), centred: true))
            }
            line.append(linked(link.title, to: link.url, font: .systemFont(ofSize: size), centred: true))
        }
        return line
    }

    private static func heading(_ package: Acknowledgement) -> NSAttributedString {
        let line = NSMutableAttributedString(string: "\n")
        let font = NSFont.systemFont(ofSize: size, weight: .semibold)
        if let page = package.page {
            line.append(linked(package.name, to: page, font: font, centred: false))
        } else {
            line.append(styled(package.name, font: font))
        }
        if let version = package.version {
            line.append(styled(" " + version, font: .systemFont(ofSize: size), colour: .secondaryLabelColor))
        }
        line.append(plain("\n"))
        return line
    }

    private static func plain(_ string: String) -> NSAttributedString {
        styled(string, font: .systemFont(ofSize: size))
    }

    private static func styled(
        _ string: String, font: NSFont, colour: NSColor = .labelColor, centred: Bool = false
    ) -> NSAttributedString {
        NSAttributedString(string: string, attributes: [
            .font: font,
            .foregroundColor: colour,
            .paragraphStyle: paragraph(centred: centred),
        ])
    }

    private static func linked(_ string: String, to url: URL, font: NSFont, centred: Bool) -> NSAttributedString {
        NSAttributedString(string: string, attributes: [
            .font: font,
            .link: url,
            .paragraphStyle: paragraph(centred: centred),
        ])
    }

    private static func paragraph(centred: Bool) -> NSParagraphStyle {
        let style = NSMutableParagraphStyle()
        style.alignment = centred ? .center : .natural
        return style
    }
}
