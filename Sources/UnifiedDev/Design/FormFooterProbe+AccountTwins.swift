import Core
import SwiftUI

#if DEBUG
extension FormFooterProbe {
    struct AccountTwinsScreen: View {
        static let size = CGSize(width: 680, height: 1_500)

        private static let added = Date(timeIntervalSince1970: 1_793_000_000)

        var body: some View {
            Form {
                AgentAccountRows(options: options, failure: nil, onPick: { _, _ in }, onAddAccount: nil)
                AgentAccountsSection(
                    panel: panel, activity: .idle, removalNotice: nil, canSignIn: true,
                    onAdd: {}, onRemove: { _ in }, onSignInAgain: { _ in }
                )
            }
            .settingsForm()
        }

        private var options: AgentAccountOptions {
            AgentAccountOptions.make(
                scope: .profile,
                choices: AgentAccountChoices(profile: [.claudeCode: AgentAccountID("client-3f2a9b1c")]),
                standings: standings,
                outsideProfile: true
            )
        }

        private var panel: AgentAccountPanel {
            AgentAccountPanel.make(
                provider: .claudeCode, standings: standings,
                orphans: [home("lab-77aa01cc", daysLater: 5), home("lab-91d0be34", daysLater: 9)],
                codexStorageMode: .file
            )
        }

        private var standings: [AgentAccountStanding] {
            [
                standing(home("client-3f2a9b1c", label: "Client")),
                standing(home("client-0b7d5e21", label: "Client", daysLater: 3)),
                standing(home("studio-5c11d0aa", label: "Studio"), email: "ada@relay.example"),
                standing(home("night-e4400b1f", label: "Night"), email: "ada@relay.example"),
            ]
        }

        private func standing(_ home: AgentAccountHome, email: String? = nil) -> AgentAccountStanding {
            AgentAccountStanding(
                home: home, identity: AgentAccountIdentity(email: email),
                cliReport: email == nil ? .claimsNoSession : .claimsSession, isolationDoubt: nil
            )
        }

        private func home(_ identifier: String, label: String = "", daysLater days: Double = 0) -> AgentAccountHome {
            AgentAccountHome(
                provider: .claudeCode,
                id: AgentAccountID(identifier),
                directory: URL(filePath: "/Users/ada/accounts/claudeCode/\(identifier)", directoryHint: .isDirectory),
                isDefault: false,
                label: label,
                createdAt: Self.added.addingTimeInterval(days * 86_400)
            )
        }
    }
}
#endif
