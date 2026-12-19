import Foundation

public struct Acknowledgement: Equatable, Sendable {
    public let name: String
    public let version: String?
    public let page: URL?
    public let licence: String?

    public init(name: String, version: String?, page: URL?, licence: String?) {
        self.name = name
        self.version = version
        self.page = page
        self.licence = licence
    }
}

public enum Acknowledgements {
    public static let resolvedFileName = "Package.resolved"
    public static let packagesDirectoryName = "Packages"

    private struct Resolved: Decodable {
        let pins: [Pin]
    }

    private struct Pin: Decodable {
        struct State: Decodable {
            let version: String?
            let revision: String?
        }

        let identity: String
        let location: String
        let state: State
    }

    public static func licenceFileName(for identity: String) -> String {
        "\(identity).txt"
    }

    public static func read(from directory: URL) -> [Acknowledgement] {
        guard let resolved = try? Data(contentsOf: directory.appending(path: resolvedFileName)) else {
            return []
        }
        let packages = directory.appending(path: packagesDirectoryName)
        return build(resolved: resolved) { identity in
            try? String(
                contentsOf: packages.appending(path: licenceFileName(for: identity)), encoding: .utf8
            )
        }
    }

    public static func build(resolved: Data, licence: (String) -> String?) -> [Acknowledgement] {
        guard let decoded = try? JSONDecoder().decode(Resolved.self, from: resolved) else { return [] }
        return decoded.pins
            .map { pin in
                Acknowledgement(
                    name: name(of: pin),
                    version: pin.state.version ?? pin.state.revision.map { String($0.prefix(7)) },
                    page: page(of: pin.location),
                    licence: licence(pin.identity).flatMap(trimmed)
                )
            }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    private static func name(of pin: Pin) -> String {
        let last = pin.location.split(separator: "/").last.map(String.init) ?? pin.identity
        let bare = last.hasSuffix(".git") ? String(last.dropLast(4)) : last
        return bare.isEmpty ? pin.identity : bare
    }

    private static func page(of location: String) -> URL? {
        guard let url = URL(string: location), url.scheme == "https" else { return nil }
        guard url.pathExtension == "git" else { return url }
        return url.deletingPathExtension()
    }

    private static func trimmed(_ text: String) -> String? {
        let kept = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return kept.isEmpty ? nil : kept
    }
}
