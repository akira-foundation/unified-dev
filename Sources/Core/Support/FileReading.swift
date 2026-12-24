import Foundation

enum FileReading: Equatable {
    case absent
    case unreadable
    case contents(Data)

    static func of(_ path: String, atMost mostBytes: Int) -> FileReading {
        guard FileManager.default.fileExists(atPath: path) else {
            return (try? FileManager.default.attributesOfItem(atPath: path)) == nil ? .absent : .unreadable
        }
        let file = URL(fileURLWithPath: path).resolvingSymlinksInPath()
        guard let values = try? file.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]),
              values.isRegularFile == true, let size = values.fileSize, size <= mostBytes,
              let data = try? Data(contentsOf: file)
        else { return .unreadable }
        return .contents(data)
    }

    private static let headerBytes = 32
    private static let processors: Set<UInt32> = [0x0100_000C, 0x0100_0007]
    private static let executableFile: UInt32 = 2
    private static let mostSlices: UInt32 = 8

    static func isCompiled(_ contents: Data) -> Bool {
        let header = [UInt8](contents.prefix(headerBytes))
        guard header.count == headerBytes else { return false }
        func number(at offset: Int) -> UInt32 {
            header[offset..<offset + 4].reversed().reduce(0) { $0 << 8 | UInt32($1) }
        }
        if number(at: 0) == 0xFEED_FACF {
            return processors.contains(number(at: 4)) && number(at: 12) == executableFile
        }
        return number(at: 0).byteSwapped == 0xCAFE_BABE && (1...mostSlices).contains(number(at: 4).byteSwapped)
            && processors.contains(number(at: 8).byteSwapped)
    }

    static func isCompiled(_ path: String) -> Bool {
        guard (try? FileManager.default.attributesOfItem(atPath: (path as NSString).resolvingSymlinksInPath))?[.type]
            as? FileAttributeType == .typeRegular, let file = FileHandle(forReadingAtPath: path) else { return false }
        defer { try? file.close() }
        return isCompiled((try? file.read(upToCount: headerBytes)) ?? Data())
    }
}
