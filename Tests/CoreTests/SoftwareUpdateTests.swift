import Foundation
import Testing
@testable import Core

@Suite("Software update")
struct SoftwareUpdateTests {
    private static let releaseJSON = """
    {
      "tag_name": "v1.5.0",
      "html_url": "https://github.com/akira-foundation/unified-dev/releases/tag/v1.5.0",
      "body": "### Features\\n\\n- Something new",
      "prerelease": false,
      "draft": false,
      "assets": [
        {
          "name": "unified_dev_1.5.0_aarch64.dmg",
          "browser_download_url": "https://github.com/akira-foundation/unified-dev/releases/download/v1.5.0/unified_dev_1.5.0_aarch64.dmg",
          "size": 9000,
          "digest": null
        },
        {
          "name": "unified_dev_1.5.0_aarch64.zip",
          "browser_download_url": "https://github.com/akira-foundation/unified-dev/releases/download/v1.5.0/unified_dev_1.5.0_aarch64.zip",
          "size": 4096,
          "digest": "sha256:9F86D081884C7D659A2FEAA0C55AD015A3BF4F1B2B0B822CD15D6C15B0F00A08"
        }
      ]
    }
    """

    private func release(_ json: String = releaseJSON) throws -> GitHubRelease {
        try GitHubRelease.decode(Data(json.utf8))
    }

    private func current(_ text: String) throws -> ReleaseVersion {
        try #require(ReleaseVersion(text))
    }

    @Test("GitHub's latest release decodes into a version, notes and assets")
    func decodesLatestRelease() throws {
        let release = try release()

        #expect(release.tag == "v1.5.0")
        #expect(release.version.description == "1.5.0")
        #expect(release.notes.contains("Something new"))
        #expect(release.assets.count == 2)
        #expect(release.asset(named: "unified_dev_1.5.0_aarch64.zip")?.size == 4096)
    }

    @Test("The asset digest is read as lowercase hex, and a missing one stays missing")
    func readsDigest() throws {
        let release = try release()

        #expect(
            release.asset(named: "unified_dev_1.5.0_aarch64.zip")?.sha256
                == "9f86d081884c7d659a2feaa0c55ad015a3bf4f1b2b0b822cd15d6c15b0f00a08"
        )
        #expect(release.asset(named: "unified_dev_1.5.0_aarch64.dmg")?.sha256 == nil)
        #expect(GitHubRelease.sha256(fromDigest: "sha256:short") == nil)
        #expect(GitHubRelease.sha256(fromDigest: "md5:9f86d081") == nil)
    }

    @Test("A release whose tag is not a version is refused")
    func refusesUnversionedTag() {
        let json = Self.releaseJSON.replacingOccurrences(of: "\"v1.5.0\"", with: "\"nightly\"")
        #expect(throws: GitHubRelease.DecodingTrouble.notAVersion(tag: "nightly")) {
            try GitHubRelease.decode(Data(json.utf8))
        }
        #expect(throws: GitHubRelease.DecodingTrouble.unreadable) {
            try GitHubRelease.decode(Data("{}".utf8))
        }
    }

    @Test("A newer release with the zip for this Mac is offered for install")
    func offersNewerRelease() throws {
        let release = try release()
        let offer = SoftwareUpdate.offer(for: release, currentVersion: try current("1.4.2"), skippedVersion: nil)

        guard case .install(let offered, let asset) = offer else {
            Issue.record("expected an install offer, got \(offer)")
            return
        }
        #expect(offered.version.description == "1.5.0")
        #expect(asset.name == "unified_dev_1.5.0_aarch64.zip")
    }

    @Test("The same or an older release is not offered")
    func sameVersionIsUpToDate() throws {
        let release = try release()
        #expect(SoftwareUpdate.offer(for: release, currentVersion: try current("1.5.0"), skippedVersion: nil) == .upToDate)
        #expect(SoftwareUpdate.offer(for: release, currentVersion: try current("2.0.0"), skippedVersion: nil) == .upToDate)
    }

    @Test("A version the person skipped stays skipped")
    func skippedVersion() throws {
        let release = try release()
        #expect(
            SoftwareUpdate.offer(for: release, currentVersion: try current("1.4.0"), skippedVersion: "1.5.0")
                == .skipped(release)
        )
    }

    @Test("A prerelease or a draft is never offered")
    func prereleasesAreIgnored() throws {
        let prerelease = try release(Self.releaseJSON.replacingOccurrences(of: "\"prerelease\": false", with: "\"prerelease\": true"))
        let draft = try release(Self.releaseJSON.replacingOccurrences(of: "\"draft\": false", with: "\"draft\": true"))
        let beta = try release(Self.releaseJSON.replacingOccurrences(of: "\"v1.5.0\"", with: "\"v1.5.0-beta.1\""))

        for candidate in [prerelease, draft, beta] {
            #expect(SoftwareUpdate.offer(for: candidate, currentVersion: try current("1.4.0"), skippedVersion: nil) == .upToDate)
        }
    }

    @Test("A release with no zip for this Mac is reported rather than installed")
    func missingAsset() throws {
        let json = Self.releaseJSON.replacingOccurrences(of: "unified_dev_1.5.0_aarch64.zip", with: "unified_dev_1.5.0_x86_64.zip")
        let release = try release(json)
        #expect(
            SoftwareUpdate.offer(for: release, currentVersion: try current("1.4.0"), skippedVersion: nil)
                == .missingAsset(release)
        )
    }

    @Test("Only a stamped release build updates itself")
    func availabilityFollowsBuildIdentity() throws {
        #expect(SoftwareUpdate.availability(of: .local) == .localBuild)
        #expect(SoftwareUpdate.availability(of: .master(commit: "abc1234")) == .localBuild)
        #expect(
            SoftwareUpdate.availability(of: .release(version: "1.4.0", build: "431"))
                == .available(currentVersion: try current("1.4.0"))
        )
    }

    @Test("A check is due once a day")
    func checkIsDaily() {
        let now = Date(timeIntervalSince1970: 1_000_000)
        #expect(SoftwareUpdate.isDue(lastCheckedAt: nil, now: now))
        #expect(!SoftwareUpdate.isDue(lastCheckedAt: now.addingTimeInterval(-3_600), now: now))
        #expect(SoftwareUpdate.isDue(lastCheckedAt: now.addingTimeInterval(-86_400), now: now))
    }

    @Test("A clock that ran ahead does not postpone the next check")
    func futureCheckIsDue() {
        let now = Date(timeIntervalSince1970: 1_000_000)
        #expect(SoftwareUpdate.isDue(lastCheckedAt: now.addingTimeInterval(3_600), now: now))
    }

    @Test("A background check that finds a release still uploading its zip looks again soon")
    func missingAssetIsNotRecordedInBackground() throws {
        let release = try release()
        #expect(!SoftwareUpdate.recordsCheck(of: .missingAsset(release), userInitiated: false))
        #expect(SoftwareUpdate.recordsCheck(of: .missingAsset(release), userInitiated: true))
        #expect(SoftwareUpdate.recordsCheck(of: .upToDate, userInitiated: false))
    }

    @Test("A beta build is offered the stable release it leads to")
    func prereleaseBuildGetsStable() throws {
        let offer = SoftwareUpdate.offer(for: try release(), currentVersion: try current("1.5.0-beta.1"), skippedVersion: nil)
        guard case .install = offer else {
            Issue.record("expected an install offer, got \(offer)")
            return
        }
    }

    @Test("Only github.com over https is trusted for the release page and its downloads")
    func onlyGitHubURLsAreTrusted() throws {
        let foreignPage = Self.releaseJSON.replacingOccurrences(
            of: "https://github.com/akira-foundation/unified-dev/releases/tag/v1.5.0",
            with: "file:///Applications/Calculator.app"
        )
        #expect(throws: GitHubRelease.DecodingTrouble.unreadable) {
            try GitHubRelease.decode(Data(foreignPage.utf8))
        }

        let foreignAsset = Self.releaseJSON.replacingOccurrences(
            of: "https://github.com/akira-foundation/unified-dev/releases/download/v1.5.0/unified_dev_1.5.0_aarch64.zip",
            with: "http://evil.example/unified_dev_1.5.0_aarch64.zip"
        )
        let release = try release(foreignAsset)
        #expect(release.asset(named: "unified_dev_1.5.0_aarch64.zip") == nil)
        #expect(SoftwareUpdate.offer(for: release, currentVersion: try current("1.4.0"), skippedVersion: nil) == .missingAsset(release))
    }

    @Test("A release found in the background counts as checked only once it has been offered")
    func heldOfferIsNotRecorded() throws {
        let offer = SoftwareUpdate.offer(for: try release(), currentVersion: try current("1.4.0"), skippedVersion: nil)

        #expect(!SoftwareUpdate.recordsCheck(of: offer, userInitiated: false))
        #expect(SoftwareUpdate.recordsCheck(of: offer, userInitiated: true))
        #expect(SoftwareUpdate.recordsCheck(of: .skipped(try release()), userInitiated: false))
    }

    @Test("The interruption warning names what will be stopped")
    func interruptionDetail() {
        let names = (1...7).map { "workspace \($0)" }
        let detail = SoftwareUpdate.interruptionDetail(runningCount: 7, workspaceNames: names)

        #expect(SoftwareUpdate.interruptionTitle(runningCount: 1) == "An agent is still running")
        #expect(SoftwareUpdate.interruptionTitle(runningCount: 7) == "7 agents are still running")
        #expect(detail.hasPrefix("Installing this update restarts Unified Dev. The turns they are in the middle of will not be finished"))
        #expect(detail.contains("\u{2022} workspace 5"))
        #expect(!detail.contains("workspace 6"))
        #expect(detail.contains("and 2 more"))
    }
}

@Suite("What the update says about unsaved edits")
struct SoftwareUpdateUnsavedEditsTests {
    @Test("The title counts the files")
    func title() {
        #expect(SoftwareUpdate.unsavedEditsTitle(fileCount: 1) == "A file has unsaved edits")
        #expect(SoftwareUpdate.unsavedEditsTitle(fileCount: 3) == "3 files have unsaved edits")
    }

    @Test("The detail names five files and counts the rest")
    func detail() {
        let paths = (1...7).map { "/repo/Sources/File\($0).swift" }
        let detail = SoftwareUpdate.unsavedEditsDetail(paths: paths)
        #expect(detail.hasPrefix("Installing this update restarts Unified Dev, and edits that were not saved are lost."))
        #expect(detail.contains("\u{2022} File5.swift"))
        #expect(!detail.contains("File6.swift"))
        #expect(!detail.contains("/repo"))
        #expect(detail.hasSuffix("\u{2022} and 2 more"))
    }
}
