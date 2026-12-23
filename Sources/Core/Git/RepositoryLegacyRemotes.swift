import Foundation

enum RepositoryLegacyRemotes {
    static let folders = ["remotes", "branches"]

    static func entries(in gitDirectory: String) throws -> [RepositoryConfigEntry] {
        try folders.flatMap { folder in
            let directory = "\(gitDirectory)/\(folder)"
            guard FileManager.default.fileExists(atPath: directory) else { return [RepositoryConfigEntry]() }
            return try FileManager.default.contentsOfDirectory(atPath: directory).sorted().map { name in
                let path = "\(directory)/\(name)"
                guard (try? FileManager.default.attributesOfItem(atPath: path)[.type] as? FileAttributeType) == .typeRegular else {
                    throw RepositorySetupTrouble.oddRemote(path)
                }
                return RepositoryConfigEntry(
                    name: ".git/\(folder)/\(name)",
                    value: String(decoding: try Data(contentsOf: URL(fileURLWithPath: path)), as: UTF8.self)
                )
            }
        }
    }
}
