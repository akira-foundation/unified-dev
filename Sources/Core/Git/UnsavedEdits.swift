public enum UnsavedEdits {
    public static func refusal(filename: String) -> String {
        "\(filename) has unsaved edits. Save or discard them first."
    }
}
