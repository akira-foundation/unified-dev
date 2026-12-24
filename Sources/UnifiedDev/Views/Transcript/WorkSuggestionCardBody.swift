import SwiftUI
import Core

struct WorkSuggestionCardBody: View {
    var suggestion: WorkSuggestion
    var context: WorkSuggestionCard.Context
    var isPressing: Bool
    var openingFailure: String?
    var onPress: (WorkSuggestionCard.Action) -> Void
    var onOpenStarted: () -> Void
    var onChooseProfile: (ProfileID) -> Void = { _ in }
    var onOpenProfile: (Profile) -> Void = { _ in }

    @State private var showsPrompt = false

    var body: some View {
        VStack(alignment: .leading, spacing: TranscriptLayout.tight) {
            Label(WorkSuggestionCard.heading(for: suggestion), systemImage: WorkSuggestionSidebarMark.symbol)
                .font(Typo.micro)
                .foregroundStyle(Palette.textTertiary)

            Text(suggestion.title)
                .font(Typo.bodyEmphasis)
                .foregroundStyle(Palette.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)

            Text(suggestion.why)
                .font(Typo.body)
                .foregroundStyle(Palette.textSecondary)
                .fixedSize(horizontal: false, vertical: true)

            if let line = WorkSuggestionCard.targetLine(for: suggestion, in: context) {
                Text(line)
                    .font(Typo.caption)
                    .foregroundStyle(Palette.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            WorkSuggestionDestinationRows(
                suggestion: suggestion, context: context, isPressing: isPressing, openingFailure: openingFailure,
                onChooseProfile: onChooseProfile, onOpenProfile: onOpenProfile
            )

            DisclosureGroup(isExpanded: $showsPrompt) {
                Text(suggestion.prompt)
                    .font(Typo.codeSmall)
                    .foregroundStyle(Palette.textPrimary)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } label: {
                Text(WorkSuggestionCard.promptLabel(for: suggestion))
                    .font(Typo.caption)
                    .foregroundStyle(Palette.textSecondary)
            }

            setupQuestion
            status
            offers
        }
        .padding(Metrics.inset)
        .frame(maxWidth: TranscriptLayout.proseMeasure, alignment: .leading)
        .background(Palette.surfaceRaised, in: RoundedRectangle(cornerRadius: Metrics.corner))
        .overlay {
            RoundedRectangle(cornerRadius: Metrics.corner)
                .strokeBorder(Palette.border, lineWidth: Metrics.outline)
        }
        .contextMenu {
            if WorkSuggestionCard.opensAsDraft(suggestion, in: context) {
                Button(WorkSuggestionCard.openAsDraftTitle) { onPress(.openAsDraft) }
                    .disabled(isPressing)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(WorkSuggestionCard.accessibilityLabel(for: suggestion))
    }

    @ViewBuilder
    private var setupQuestion: some View {
        if let question = WorkSuggestionCard.question(for: suggestion, in: context) {
            WorkSuggestionSetupQuestion(question: question)
        }
    }

    @ViewBuilder
    private var status: some View {
        if let line = WorkSuggestionCard.statusLine(for: suggestion, in: context) {
            if WorkSuggestionCard.openTarget(for: suggestion) != nil {
                Button {
                    onOpenStarted()
                } label: {
                    HStack(spacing: Metrics.spacingSmall) {
                        Text(line)
                        Image(systemName: "arrow.right").accessibilityHidden(true)
                    }
                }
                .buttonStyle(.plain)
                .font(Typo.caption)
                .foregroundStyle(Palette.link)
                .pointerStyle(.link)
            } else {
                Text(line)
                    .font(Typo.caption)
                    .foregroundStyle(suggestion.state == .pending ? Palette.negative : Palette.textTertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    @ViewBuilder
    private var offers: some View {
        let offers = WorkSuggestionCard.offers(for: suggestion, in: context)
        if !offers.isEmpty {
            HStack(spacing: Metrics.spacingWide) {
                ForEach(offers, id: \.action) { offer in
                    if offer.isProminent {
                        Button(offer.title) { onPress(offer.action) }
                            .buttonStyle(.borderedProminent)
                            .accessibilityLabel(offer.accessibilityLabel)
                    } else {
                        Button(offer.title) { onPress(offer.action) }
                            .buttonStyle(.bordered)
                            .accessibilityLabel(offer.accessibilityLabel)
                    }
                }
            }
            .controlSize(.small)
            .disabled(isPressing)
        }
    }
}
