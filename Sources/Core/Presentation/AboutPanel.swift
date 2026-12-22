import Foundation

public struct AboutLink: Equatable, Sendable {
    public let title: String
    public let url: URL

    public init(title: String, url: URL) {
        self.title = title
        self.url = url
    }
}

public struct AboutVersion: Equatable, Sendable {
    public let application: String
    public let build: String

    public init(application: String, build: String) {
        self.application = application
        self.build = build
    }
}

public enum AboutPanel {
    public static let name = "Unified Dev"
    public static let site = URL(string: "https://unifieddev.app")!
    public static let acknowledgementsTitle = "Acknowledgements"
    public static let acknowledgementsLink = URL(string: "unifieddev-about:acknowledgements")!

    public static func version(
        for identity: BuildIdentity,
        built: Date?,
        now: Date = Date(),
        locale: Locale = .autoupdatingCurrent,
        timeZone: TimeZone = .autoupdatingCurrent
    ) -> AboutVersion {
        switch identity {
        case .release(let version, let build):
            AboutVersion(application: version, build: build == version ? "" : build)
        case .master(let commit):
            AboutVersion(application: BuildIdentity.local.line, build: String(commit.prefix(7)))
        case .local:
            AboutVersion(
                application: BuildIdentity.local.line,
                build: built.map {
                    BuildTimestamp.line($0, now: now, locale: locale, timeZone: timeZone)
                } ?? ""
            )
        }
    }

    public static func releaseNotesURL(for identity: BuildIdentity) -> URL {
        guard case .release(let version, _) = identity else { return AppRepository.releasesURL }
        return AppRepository.releaseURL(tag: "v\(version)")
    }

    public static func newIssueURL(for identity: BuildIdentity) -> URL {
        AppRepository.newIssueURL(title: "", body: "\(name) \(identity.value)\n\n")
    }

    public static func links(for identity: BuildIdentity) -> [AboutLink] {
        [
            AboutLink(title: "Website", url: site),
            AboutLink(title: "Release Notes", url: releaseNotesURL(for: identity)),
            AboutLink(title: "GitHub", url: AppRepository.page),
            AboutLink(title: "Report an Issue", url: newIssueURL(for: identity)),
            AboutLink(title: acknowledgementsTitle, url: acknowledgementsLink),
        ]
    }
}
