extension ReviewCommentDiscard {
    public static func files(
        drafts: [String: String], rewrites: [ReviewCommentID: String], comments: [ReviewComment]
    ) -> [String] {
        let written = drafts.filter { needed(closing: $0.value, replacing: nil) != nil }.keys
        let rewritten = comments.filter { needed(closing: rewrites[$0.id] ?? "", replacing: $0.body) != nil }
        return Set(written).union(rewritten.map(\.filePath)).sorted()
    }
}
