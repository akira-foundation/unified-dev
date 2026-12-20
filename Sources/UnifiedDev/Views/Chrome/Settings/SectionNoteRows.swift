import Core
import SwiftUI

struct SectionNoteRows: View {
    let notes: SectionNotes

    var body: some View {
        ForEach(Array(notes.rows.enumerated()), id: \.offset) { _, note in
            Text(note.text)
                .foregroundStyle(ink(note.tone))
                .settingsFootnote()
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func ink(_ tone: SectionNote.Tone) -> Color {
        switch tone {
        case .secondary: Palette.textSecondary
        case .negative: Palette.negative
        }
    }
}
