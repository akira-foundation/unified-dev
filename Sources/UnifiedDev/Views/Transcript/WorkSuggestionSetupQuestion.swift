import SwiftUI
import Core

struct WorkSuggestionSetupQuestion: View {
    var question: RepositorySetupQuestion

    var body: some View {
        VStack(alignment: .leading, spacing: TranscriptLayout.tight) {
            Text(WorkSuggestionWording.question(question))
                .font(Typo.caption)
                .foregroundStyle(Palette.negative)
                .fixedSize(horizontal: false, vertical: true)

            Text(question.findings.map(\.line).joined(separator: "\n"))
                .font(Typo.codeSmall)
                .foregroundStyle(Palette.textPrimary)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)

            Text(WorkSuggestionWording.questionAdvice)
                .font(Typo.caption)
                .foregroundStyle(Palette.textSecondary)
                .fixedSize(horizontal: false, vertical: true)

            if question.hasScripts {
                Text(WorkSuggestionWording.withoutScriptsAdvice)
                    .font(Typo.caption)
                    .foregroundStyle(Palette.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}
