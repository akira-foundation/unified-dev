import SwiftUI
import Core

struct WorkSuggestionDestinationRows: View {
    var suggestion: WorkSuggestion
    var context: WorkSuggestionCard.Context
    var isPressing: Bool
    var openingFailure: String?
    var onChooseProfile: (ProfileID) -> Void
    var onOpenProfile: (Profile) -> Void

    var body: some View {
        let choices = WorkSuggestionCard.profileChoices(for: suggestion, in: context)
        let notices = WorkSuggestionCard.notices(for: suggestion, in: context)
        if !choices.isEmpty, let landing = context.destination?.profile {
            Picker(WorkSuggestionCard.profilePickerTitle, selection: Binding(
                get: { landing.id }, set: { onChooseProfile($0) }
            )) {
                ForEach(choices) { profile in
                    ProfileMenuLabel(profile: profile).tag(profile.id)
                }
            }
            .pickerStyle(.menu)
            .font(Typo.caption)
            .controlSize(.small)
            .fixedSize()
            .disabled(isPressing)
        }
        ForEach(notices) { notice in
            Text(notice.text)
                .font(Typo.caption)
                .foregroundStyle(Palette.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            if let profile = notice.opens, let title = notice.openTitle {
                Button(title) { onOpenProfile(profile) }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(isPressing)
            }
        }
        if notices.contains(where: { $0.opens != nil }) {
            Text(WorkSuggestionWording.openingReach)
                .font(Typo.caption)
                .foregroundStyle(Palette.textTertiary)
                .fixedSize(horizontal: false, vertical: true)
            if let openingFailure {
                Text(openingFailure)
                    .font(Typo.caption)
                    .foregroundStyle(Palette.negative)
            }
        }
    }
}
