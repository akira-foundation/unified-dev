import Foundation

public struct LocatedApp: Sendable, Hashable {
    public let app: ExternalApp
    public let url: URL
}

public struct InstalledAppLocator: Sendable {
    private let folders: [URL]
    private let registered: @Sendable (String) -> URL?
    private let bundleID: @Sendable (URL) -> String?
    private let listing: @Sendable (URL) -> [String]

    public init(
        folders: [URL] = Self.applicationFolders,
        registered: @escaping @Sendable (String) -> URL?,
        bundleID: @escaping @Sendable (URL) -> String? = { Bundle(url: $0)?.bundleIdentifier },
        listing: @escaping @Sendable (URL) -> [String] = {
            (try? FileManager.default.contentsOfDirectory(atPath: $0.path)) ?? []
        }
    ) {
        self.folders = folders
        self.registered = registered
        self.bundleID = bundleID
        self.listing = listing
    }

    public func locate(_ apps: [ExternalApp]) -> [LocatedApp] {
        let names = LazyListings(folders: folders, listing: listing)
        return apps.compactMap { app in
            url(of: app, names: names).map { LocatedApp(app: app, url: $0) }
        }
    }

    private func url(of app: ExternalApp, names: LazyListings) -> URL? {
        for identifier in app.bundleIDs {
            if let url = registered(identifier) { return url }
        }
        let expected = folders.lazy.map { $0.appendingPathComponent(app.fileName) }
        if let url = expected.first(where: { app.matches(bundleID: bundleID($0)) }) { return url }
        return names.all.first { app.matchesFileName($0.lastPathComponent) && app.matches(bundleID: bundleID($0)) }
    }

    public static let applicationFolders: [URL] = [
        "/Applications",
        "/Applications/Utilities",
        "/Applications/Setapp",
        "/System/Applications",
        "/System/Applications/Utilities",
        NSHomeDirectory() + "/Applications",
        NSHomeDirectory() + "/Applications/JetBrains Toolbox",
    ].map { URL(fileURLWithPath: $0, isDirectory: true) }

    private final class LazyListings {
        private let folders: [URL]
        private let listing: (URL) -> [String]

        init(folders: [URL], listing: @escaping (URL) -> [String]) {
            self.folders = folders
            self.listing = listing
        }

        lazy var all: [URL] = folders.flatMap { folder in
            listing(folder).map { folder.appendingPathComponent($0) }
        }
    }
}
