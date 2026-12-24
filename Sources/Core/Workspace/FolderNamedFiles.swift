import Foundation

struct FolderNamedFiles: Sendable {
    static let mostBytes = 1_000_000
    static let mostCompiledBytes = 200_000_000
    private static let extensions: Set<String> = [
        "sh", "bash", "zsh", "fish", "command", "js", "mjs", "cjs", "ts", "mts", "cts", "py", "rb", "pl", "php", "swift",
        "mk", "go", "awk", "lua",
    ]

    private(set) var programs: [FolderProgram] = []
    private(set) var unreadable: [String] = []

    init(namedBy texts: [FolderNamingText], in root: String, place: String? = nil) {
        let listings = FolderListings(in: root)
        var walk = FolderNameWalk(texts, in: root, mayExist: listings.holds)
        while let name = walk.next() {
            let shown = place.map { "\($0)/\(name.path)" } ?? name.path
            switch Self.read(name, in: root) {
            case .absent: continue
            case .unreadable: unreadable.append("\(shown) cannot be read")
            case .contents(let contents):
                let program = FolderProgram.file(.file, shown, contents)
                walk.follow(program, at: name.path)
                if !programs.contains(where: { $0.name == shown }) { programs.append(program) }
            }
            guard programs.count <= FolderNameWalk.mostFiles else {
                unreadable.append(FolderNameWalk.tooMany)
                break
            }
        }
        if walk.isTooMuch { unreadable.append(FolderNameWalk.tooMany) }
        programs.sort { $0.name < $1.name }
    }

    init(namedBy programs: [FolderProgram], in root: String) {
        self.init(
            namedBy: programs.filter { !$0.isCompiled }.map {
                FolderNamingText(contents: $0.contents, name: $0.name)
            },
            in: root
        )
    }

    static func isProgram(_ name: FolderName, isExecutable: Bool) -> Bool {
        let file = (name.path as NSString).lastPathComponent
        if name.use == .interpreted || name.use == .nearRunner && !file.hasPrefix(".env") { return true }
        return isExecutable || extensions.contains((file as NSString).pathExtension.lowercased())
    }

    static func saysItRuns(_ contents: Data) -> Bool { contents.starts(with: Data("#!".utf8)) }

    private static func read(_ name: FolderName, in root: String) -> FileReading {
        let full = "\(root)/\(name.path)"
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: full, isDirectory: &isDirectory), !isDirectory.boolValue else {
            return .absent
        }
        let isProgram = isProgram(name, isExecutable: FileManager.default.isExecutableFile(atPath: full))
        let isCompiled = isProgram && FileReading.isCompiled(full)
        if isCompiled, name.use == .interpreted { return .unreadable }
        guard case .contents(let contents) = FileReading.of(full, atMost: isCompiled ? mostCompiledBytes : mostBytes) else {
            return isProgram ? .unreadable : .absent
        }
        return isProgram || saysItRuns(contents) ? .contents(contents) : .absent
    }
}
