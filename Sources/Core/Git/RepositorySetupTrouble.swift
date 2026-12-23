import Foundation

enum RepositorySetupTrouble: Error, Equatable, LocalizedError {
    case unknownListing
    case tooManyIncludedFiles
    case oddIncludedFile(String)

    var errorDescription: String? {
        switch self {
        case .unknownListing: "git listed its configuration in a form Unified Dev does not know"
        case .tooManyIncludedFiles: "its configuration includes too many other files"
        case .oddIncludedFile(let path): "its configuration includes \(path), which is not an ordinary file"
        }
    }
}
