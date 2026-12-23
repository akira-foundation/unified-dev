import Foundation
import Synchronization
import Testing
@testable import Core

@Suite("Where an installed application is found")
struct InstalledAppLocatorTests {
    private let folder = URL(filePath: "/Apps", directoryHint: .isDirectory)
    private let extras = URL(filePath: "/Extras", directoryHint: .isDirectory)
    private let zed = ExternalApp(bundleID: "dev.zed.Zed", name: "Zed", targets: .both)
    private let storm = ExternalApp(
        bundleID: "com.jetbrains.PhpStorm", name: "PhpStorm", targets: .both, variantIDs: ["com.jetbrains.PhpStorm-EAP"]
    )

    private func locator(
        registered: [String: String] = [:],
        bundles: [String: String] = [:],
        onListing: @escaping @Sendable () -> Void = {}
    ) -> InstalledAppLocator {
        InstalledAppLocator(
            folders: [folder, extras],
            registered: { registered[$0].map { URL(filePath: $0) } },
            bundleID: { bundles[$0.path] },
            listing: { folder in
                onListing()
                return bundles.keys.sorted().map { URL(filePath: $0) }
                    .filter { $0.deletingLastPathComponent().path == folder.path }
                    .map(\.lastPathComponent)
            }
        )
    }

    @Test("the registered copy wins, under any of the application's identifiers")
    func theRegisteredCopyWins() {
        let found = locator(
            registered: ["com.jetbrains.PhpStorm-EAP": "/Elsewhere/PhpStorm.app"],
            bundles: ["/Apps/PhpStorm.app": "com.jetbrains.PhpStorm"]
        ).locate([storm])

        #expect(found.map(\.url.path) == ["/Elsewhere/PhpStorm.app"])
    }

    @Test("an unregistered copy is found by its file name, then by a versioned one")
    func anUnregisteredCopyIsFound() {
        let found = locator(bundles: [
            "/Extras/Zed.app": "dev.zed.Zed",
            "/Apps/PhpStorm 2026.1.app": "com.jetbrains.PhpStorm",
        ]).locate([zed, storm])

        #expect(found.map(\.app) == [zed, storm])
        #expect(found.map(\.url.path) == ["/Extras/Zed.app", "/Apps/PhpStorm 2026.1.app"])
    }

    @Test("the plain file name wins over a versioned one, and an earlier folder over a later one")
    func theOrderOfTheFallbacks() {
        let named = locator(bundles: ["/Apps/Zed 2.app": "dev.zed.Zed", "/Extras/Zed.app": "dev.zed.Zed"])
        let twice = locator(bundles: ["/Apps/Zed.app": "dev.zed.Zed", "/Extras/Zed.app": "dev.zed.Zed"])

        #expect(named.locate([zed]).map(\.url.path) == ["/Extras/Zed.app"])
        #expect(twice.locate([zed]).map(\.url.path) == ["/Apps/Zed.app"])
    }

    @Test("an application removed right after it was found does not bring the scan down")
    func anApplicationRemovedDuringTheScan() {
        let answers = Mutex([URL(filePath: "/Elsewhere/Zed.app")])
        let locator = InstalledAppLocator(
            folders: [], registered: { _ in answers.withLock { $0.popLast() } }
        )

        #expect(locator.locate([zed]).map(\.url.path) == ["/Elsewhere/Zed.app"])
    }

    @Test("a bundle that matches by name alone, or by identifier alone, is not the application")
    func anImpostorIsRefused() {
        #expect(locator(bundles: ["/Apps/Zed.app": "org.example.other"]).locate([zed]).isEmpty)
        #expect(locator(bundles: ["/Apps/Renamed.app": "dev.zed.Zed"]).locate([zed]).isEmpty)
    }

    @Test("the folders are listed only when needed, and once for the whole catalogue")
    func eachFolderIsListedOnce() {
        let listings = Mutex(0)

        _ = locator(registered: ["dev.zed.Zed": "/Elsewhere/Zed.app"], onListing: { listings.withLock { $0 += 1 } })
            .locate([zed])
        #expect(listings.withLock { $0 } == 0)
        _ = locator(onListing: { listings.withLock { $0 += 1 } }).locate([zed, storm])
        #expect(listings.withLock { $0 } == 2)
    }
}
