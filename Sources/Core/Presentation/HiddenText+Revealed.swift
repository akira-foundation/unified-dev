import Foundation

extension HiddenText {
    static func revealed(_ text: String) -> String {
        text.unicodeScalars.reduce(into: "") { shown, scalar in
            guard isInvisible(scalar) else {
                shown.unicodeScalars.append(scalar)
                return
            }
            shown += scalar == "\n" ? "\\n" : "\\u{\(String(scalar.value, radix: 16, uppercase: true))}"
        }
    }

    static func revealedLines(_ text: String) -> String {
        text.split(separator: "\n", omittingEmptySubsequences: false)
            .map { "    " + revealed($0.replacingOccurrences(of: "\t", with: "    ")) }
            .joined(separator: "\n")
    }

    private static let blankLetters: Set<UInt32> = [0x034F, 0x115F, 0x1160, 0x2800, 0x3164, 0xFFA0]

    private static func isInvisible(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.properties.generalCategory {
        case .control, .format, .lineSeparator, .paragraphSeparator, .privateUse, .unassigned: true
        case .spaceSeparator: scalar != " "
        default: blankLetters.contains(scalar.value)
        }
    }
}
