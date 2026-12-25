import AppKit
import Core
import SwiftUI

#if DEBUG
extension SpendScreenProbe {
    private static let sectionSize = CGSize(width: 620, height: 140)

    static func checkScreens(
        notRead: NSBitmapImageRep?, failed: NSBitmapImageRep?, scheme: ColorScheme
    ) -> [String] {
        guard let notRead, let failed,
              let share = PixelDifference.share(PixelGrid(notRead), PixelGrid(failed)) else {
            return ["\(scheme): the not read and failed screens could not be compared"]
        }
        return share > 0 ? [] : ["\(scheme): the screen draws the same thing for accounts not read and accounts that failed"]
    }

    static func checkAccountsSection(scheme: ColorScheme) async -> [String] {
        let cases: [(name: String, state: SpendAccountsState, words: String)] = [
            ("notRead", .notRead, SpendLines.accountsNotRead),
            ("failed", .failed, SpendLines.accountsFailed),
        ]
        var complaints: [String] = []
        var said: [PixelGrid] = []
        for (name, state, words) in cases {
            let drawn = await shoot(
                section { SpendAccountsList(state: state) },
                size: sectionSize, scheme: scheme, named: "section-\(name)-\(scheme)"
            )
            let wanted = await shoot(
                section { Text(words).settingsFootnote() },
                size: sectionSize, scheme: scheme, named: "section-\(name)-wanted-\(scheme)"
            )
            guard let drawn, let wanted else {
                complaints.append("\(name)-\(scheme): the accounts section was not written")
                continue
            }
            said.append(PixelGrid(wanted))
            if !PixelDifference.isSame(PixelGrid(drawn), PixelGrid(wanted)) {
                complaints.append("\(name)-\(scheme): the accounts section does not draw \"\(words)\"")
            }
        }
        if said.count == cases.count, PixelDifference.isSame(said[0], said[1]) {
            complaints.append("\(scheme): the comparison cannot tell the two sentences apart")
        }
        return complaints
    }

    private static func section(@ViewBuilder _ rows: () -> some View) -> some View {
        Form { Section(SpendLines.byAccount) { rows() } }.settingsForm()
    }
}
#endif
