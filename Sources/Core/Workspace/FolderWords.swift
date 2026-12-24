import Foundation

struct FolderWords {
    private static let loose = CharacterSet.whitespaces.union(CharacterSet(charactersIn: "'\"`;&|()<>"))
    private static let strict = loose.union(CharacterSet(charactersIn: "=,:!${}[]\\"))
    private static let quotes = CharacterSet(charactersIn: "'\"")
    private static let folderWords: Set<String> = ["cd", "pushd", "cwd", "-C", "--cwd", "--prefix", "workdir"]
    private static let importEndings = [".js", ".mjs", ".cjs", ".ts", "/index.js", "/index.ts"]
    private static let longestPath = 1_024

    private(set) var uses: [String: FolderName.Use] = [:]
    private(set) var folders: Set<String> = []
    private var before = ""
    private var command = ""
    private var runsSomething = false

    init(_ text: String, named name: String) {
        let isJSON = (name as NSString).pathExtension.lowercased().hasPrefix("json")
        let readable = Self.readable(text, droppingPermissions: isJSON)
        runsSomething = readable.components(separatedBy: Self.strict.union(.newlines)).contains(where: Self.isRunner)
        for line in readable.split(whereSeparator: \.isNewline) { read(String(line)) }
        addImports(of: text, named: name)
    }

    private mutating func read(_ line: String) {
        let words = line.components(separatedBy: Self.strict).filter { !$0.isEmpty }
        for word in words {
            if Self.folderWords.contains(before) || Self.folderWords.contains(command) { folders.insert(word) }
            if before == "-m" { addModule(word) }
            let isInterpreted = Self.isRunner(command)
            add(word, isInterpreted ? .interpreted : runsSomething ? .nearRunner : .named)
            if isInterpreted { addImport(word) }
            before = word
            if !word.hasPrefix("-"), word != "args" { command = word }
        }
        for word in line.components(separatedBy: Self.loose) where !word.isEmpty {
            add(word, runsSomething ? .nearRunner : .named)
        }
        let quoted = line.components(separatedBy: Self.quotes)
        for (index, words) in quoted.enumerated() where words.contains(" ") && words.utf8.count <= Self.longestPath {
            add(words, runsSomething ? .nearRunner : .named)
            let leading = index > 0 ? quoted[index - 1].components(separatedBy: Self.strict).last { !$0.isEmpty } : nil
            if let leading, Self.folderWords.contains(leading) { folders.insert(words) }
        }
    }

    private mutating func add(_ word: String, _ use: FolderName.Use) {
        uses[word] = max(uses[word] ?? .named, use)
        if word.hasPrefix("./") || word.hasPrefix("../") { addImport(word) }
    }

    private mutating func addImport(_ word: String) {
        guard (word as NSString).pathExtension.isEmpty else { return }
        for ending in Self.importEndings where uses[word + ending] == nil { uses[word + ending] = .named }
    }

    private mutating func addImports(of text: String, named name: String) {
        switch (name as NSString).pathExtension.lowercased() {
        case "py":
            for match in text.matches(of: /(?:^|\n)\s*(?:from\s+([\w.]+)\s+)?import\s+([\w., ]+)/) {
                let source = match.1.map(String.init)
                if let source { addModule(source) }
                for module in match.2.split(whereSeparator: { ", ".contains($0) }) {
                    addModule([source, String(module)].compactMap(\.self).joined(separator: "."))
                }
            }
        case "rb": for match in text.matches(of: /require(?:_relative)?[\s(]+['"]([^'"]+)['"]/) { add("\(match.1).rb", .named) }
        default: return
        }
    }

    private mutating func addModule(_ module: String) {
        let path = module.split(separator: ".").joined(separator: "/")
        for ending in [".py", "/__init__.py", "/__main__.py"] { add(path + ending, .named) }
    }

    private static func isRunner(_ word: String) -> Bool {
        (word as NSString).lastPathComponent.wholeMatch(
            of: /\.|source|eval|[gmn]?awk|lua|(?:ba|z|da|k|fi|c|tc)?sh|node|deno|bun|tsx|osascript|swift|(?:python|ruby|perl|php)[\d.]*/
        ) != nil
    }

    private static func readable(_ text: String, droppingPermissions: Bool) -> String {
        var text = !droppingPermissions ? text : text.replacing(/"(?:Read|Edit|MultiEdit|Write|Glob|Grep)\([^"\n]*\)"/, with: "")
        guard text.contains("\\") else { return text }
        text = text.replacing("\\/", with: "/")
        return text.replacing(/\\(?:u([0-9A-Fa-f]{4})|U([0-9A-Fa-f]{8})|x([0-9A-Fa-f]{2}))/) { match in
            let digits = match.1 ?? match.2 ?? match.3
            return digits.flatMap { UInt32($0, radix: 16) }.flatMap(Unicode.Scalar.init).map { String(Character($0)) }
                ?? String(match.0)
        }
    }
}
