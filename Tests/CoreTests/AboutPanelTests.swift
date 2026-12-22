import Foundation
import Testing
@testable import Core

@Suite("What the About panel says and where its links go")
struct AboutPanelTests {
    private let built = Date(timeIntervalSince1970: 1_800_000_000)
    private let utc = TimeZone(identifier: "UTC")!
    private let english = Locale(identifier: "en_GB")

    private func version(_ identity: BuildIdentity, built: Date? = nil) -> AboutVersion {
        AboutPanel.version(for: identity, built: built, now: self.built, locale: english, timeZone: utc)
    }

    @Test("a release shows its version, and its build only when the build differs")
    func releaseVersion() {
        #expect(version(.release(version: "1.3.2", build: "1.3.2")) == AboutVersion(application: "1.3.2", build: ""))
        #expect(version(.release(version: "1.3.2", build: "88")) == AboutVersion(application: "1.3.2", build: "88"))
    }

    @Test("a release ignores when it was assembled")
    func releaseIgnoresTheDate() {
        #expect(version(.release(version: "1.3.2", build: "88"), built: built).build == "88")
    }

    @Test("a master build is a development build with its short commit")
    func masterVersion() {
        #expect(
            version(.master(commit: "0123456789abcdef"))
                == AboutVersion(application: "Development build", build: "0123456")
        )
    }

    @Test("a local build is a development build dated when it was assembled")
    func localVersion() {
        let dated = version(.local, built: built)

        #expect(dated.application == "Development build")
        #expect(dated.build == BuildTimestamp.line(built, now: built, locale: english, timeZone: utc))
        #expect(!dated.build.isEmpty)
        #expect(version(.local).build.isEmpty)
    }

    @Test("the release notes of a release are that version's tag")
    func releaseNotesOfARelease() {
        #expect(
            AboutPanel.releaseNotesURL(for: .release(version: "1.3.2", build: "88")).absoluteString
                == "https://github.com/akira-foundation/unified-dev/releases/tag/v1.3.2"
        )
    }

    @Test("a development build has no tag, so its notes are the releases page")
    func releaseNotesOfADevelopmentBuild() {
        for identity in [BuildIdentity.local, .master(commit: "abc1234")] {
            #expect(
                AboutPanel.releaseNotesURL(for: identity).absoluteString
                    == "https://github.com/akira-foundation/unified-dev/releases"
            )
        }
    }

    @Test("a new issue opens on this repository and says which version it came from")
    func newIssueNamesTheVersion() throws {
        let url = AboutPanel.newIssueURL(for: .release(version: "1.3.2", build: "88"))
        let components = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false))

        #expect(components.host == "github.com")
        #expect(components.path == "/akira-foundation/unified-dev/issues/new")
        #expect(components.queryItems?.first { $0.name == "body" }?.value == "Unified Dev 1.3.2 (88)\n\n")
    }

    @Test("the links are the site, the notes, the repository, a new issue and the acknowledgements, in that order")
    func linksInOrder() {
        let identity = BuildIdentity.release(version: "1.3.2", build: "1.3.2")
        let links = AboutPanel.links(for: identity)

        #expect(links.map(\.title) == ["Website", "Release Notes", "GitHub", "Report an Issue", "Acknowledgements"])
        #expect(links.map(\.url) == [
            URL(string: "https://unifieddev.app")!,
            AboutPanel.releaseNotesURL(for: identity),
            AppRepository.page,
            AboutPanel.newIssueURL(for: identity),
            AboutPanel.acknowledgementsLink,
        ])
    }

    @Test("the acknowledgements link is answered inside the app, never by a browser")
    func acknowledgementsStayInTheApp() {
        let scheme = AboutPanel.acknowledgementsLink.scheme

        #expect(scheme != "http" && scheme != "https")
        #expect(scheme != "unifieddev")
        #expect(scheme?.hasPrefix("unifieddevdev") == false)
        #expect(AboutPanel.links(for: .local).filter { $0.url == AboutPanel.acknowledgementsLink }.count == 1)
    }
}
