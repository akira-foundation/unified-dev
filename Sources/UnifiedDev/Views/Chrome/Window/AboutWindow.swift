import AppKit
import Core

@MainActor
enum AboutWindow {
    static var licences: URL? {
        Bundle.main.resourceURL?.appending(path: "Licences")
    }

    static func show() {
        let before = Set(NSApp.windows.map(ObjectIdentifier.init))
        let options = options(
            identity: BuildIdentity.read(from: .main), built: BuildTimestamp.read(from: .main), licences: licences
        )
        NSApp.orderFrontStandardAboutPanel(options: options)
        for window in NSApp.windows where !before.contains(ObjectIdentifier(window)) {
            WindowRoles.mark(window, as: .reading)
        }
    }

    static func options(
        identity: BuildIdentity, built: Date?, licences: URL?
    ) -> [NSApplication.AboutPanelOptionKey: Any] {
        let version = AboutPanel.version(for: identity, built: built)
        let thanked = licences.map(Acknowledgements.read(from:)) ?? []
        return [
            .applicationName: AboutPanel.name,
            .applicationVersion: version.application,
            .version: version.build,
            .credits: AboutCredits.text(links: AboutPanel.links(for: identity), thanked: thanked),
        ]
    }
}
