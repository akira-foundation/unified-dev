import Foundation

enum RepositorySetupTrouble: Error, Equatable, LocalizedError {
    case unknownListing
    case tooManyIncludedFiles
    case oddIncludedFile(String)
    case oddRemote(String)
    case pathOnlyGitKnows(String)

    var errorDescription: String? {
        switch self {
        case .unknownListing: "git listed its configuration in a form Unified Dev does not know"
        case .tooManyIncludedFiles: "its configuration includes too many other files"
        case .oddIncludedFile(let path): "its configuration includes \(path), which Unified Dev cannot open as an ordinary file"
        case .pathOnlyGitKnows(let path): "its configuration names \(path), a path only git can work out"
        case .oddRemote(let path): "it names a remote in \(path), which is not an ordinary file"
        }
    }
}
