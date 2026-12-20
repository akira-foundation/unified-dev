import AppKit
import Core

@MainActor
enum AboutWindow {
    static var licences: URL? {
        Bundle.main.resourceURL?.appending(path: "Licences")
    }

    static var thanked: [Acknowledgement] {
        licences.map(Acknowledgements.read(from:)) ?? []
    }

    static func show() {
        let before = Set(NSApp.windows.map(ObjectIdentifier.init))
        let options = options(identity: BuildIdentity.read(from: .main), built: BuildTimestamp.read(from: .main))
        NSApp.orderFrontStandardAboutPanel(options: options)
        for window in NSApp.windows where !before.contains(ObjectIdentifier(window)) {
            WindowRoles.mark(window, as: .reading)
        }
        AboutCreditsLinks.attach()
    }

    static func options(identity: BuildIdentity, built: Date?) -> [NSApplication.AboutPanelOptionKey: Any] {
        let version = AboutPanel.version(for: identity, built: built)
        return [
            .applicationName: AboutPanel.name,
            .applicationVersion: version.application,
            .version: version.build,
            .credits: AboutCredits.text(links: AboutPanel.links(for: identity)),
        ]
    }
}
