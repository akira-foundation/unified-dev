import SwiftUI
import AppKit
import Core

struct DetectedApp: Identifiable, Hashable, Sendable {
    var id: String { app.bundleID }
    let app: ExternalApp
    let url: URL
    let icon: NSImage
}

@MainActor
enum InstalledApps {
    private static let staleAfter: TimeInterval = 60

    private static let list = InstalledAppList(staleAfter: staleAfter) {
        locator.locate(EditorCatalog.catalogue(adding: OpenInCustomApps().apps)).map { found in
            DetectedApp(app: found.app, url: found.url, icon: icon(at: found.url))
        }
    }

    private nonisolated static let locator = InstalledAppLocator(
        registered: { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) }
    )

    private static var systemDefaults: [String: DetectedApp?] = [:]
    private static var defaultsScannedAt: Date?

    static var all: [DetectedApp] { list.entries }

    static func refreshIfStale() { list.refreshIfStale() }

    static func invalidate() {
        list.invalidate()
        defaultsScannedAt = nil
        systemDefaults = [:]
    }

    static func systemDefault(forFile path: String) -> DetectedApp? {
        if let defaultsScannedAt, Date.now.timeIntervalSince(defaultsScannedAt) >= staleAfter {
            systemDefaults = [:]
        }
        if systemDefaults.isEmpty { defaultsScannedAt = .now }

        let key = (path as NSString).pathExtension.lowercased()
        if let cached = systemDefaults[key] { return cached }

        var found: DetectedApp?
        if let url = NSWorkspace.shared.urlForApplication(toOpen: URL(fileURLWithPath: path)),
           let bundleID = Bundle(url: url)?.bundleIdentifier,
           EditorCatalog.needsSystemDefaultRow(bundleID: bundleID, adding: OpenInCustomApps().apps) {
            found = DetectedApp(
                app: ExternalApp(bundleID: bundleID, name: name(of: url), targets: .file),
                url: url,
                icon: icon(at: url)
            )
        }
        systemDefaults[key] = found
        return found
    }

    nonisolated static func icon(at url: URL) -> NSImage {
        let icon = NSWorkspace.shared.icon(forFile: url.path)
        let sized = icon.copy() as? NSImage ?? icon
        sized.size = NSSize(width: 16, height: 16)
        return sized
    }

    static func name(of url: URL) -> String {
        let display = FileManager.default.displayName(atPath: url.path)
        return display.hasSuffix(".app") ? String(display.dropLast(4)) : display
    }
}
