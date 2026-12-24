public enum ArchiveScriptWording {
    public static func message(_ question: ProjectScriptQuestion, archiving workspace: String) -> String {
        guard question.canBeApproved else {
            return """
                This project was added from a suggestion, and Unified Dev cannot show you whole what its archive \
                script would run now, so nothing was removed. Read these in the project:

                \(question.text)

                If you trust them, run the script in the workspace's terminal first, then archive \(workspace) without it, \
                or choose this project's folder in Add Project, which ends these questions.
                """
        }
        return """
            This project was added from a suggestion, and you have not approved what its archive script would \
            run now, so nothing was removed. To archive \(workspace), it would run:

            \(question.text)
            """
    }
}
