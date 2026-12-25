public enum RecognisedText {
    public static func comparable(_ text: String) -> String {
        String(text.lowercased().filter { $0.isLetter || $0.isNumber }.map(settled))
    }

    private static func settled(_ character: Character) -> Character {
        switch character {
        case "1", "i": "l"
        case "0": "o"
        default: character
        }
    }
}
