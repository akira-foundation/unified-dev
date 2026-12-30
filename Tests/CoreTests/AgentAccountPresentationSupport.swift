import Foundation
@testable import Core

enum AccountFixture {
    static let user = URL(filePath: "/Users/someone")

    static func standing(
        _ home: AgentAccountHome,
        email: String? = nil,
        exists: Bool = true,
        doubt: String? = nil
    ) -> AgentAccountStanding {
        AgentAccountStanding(
            home: home,
            identity: AgentAccountIdentity(email: email),
            cliReport: .unanswered,
            isolationDoubt: doubt,
            directoryExists: exists
        )
    }

    static func identityOnDisk(of home: AgentAccountHome) -> AgentAccountIdentity {
        let files = AgentAccountInventory.read(home)
        return AgentAccountIdentity.read(home, identity: files.identity, credential: files.credential)
    }

    static func extra(_ name: String, provider: AgentKind = .claudeCode) -> AgentAccountHome {
        AgentAccountHome(
            provider: provider,
            id: AgentAccountID(name),
            directory: URL(filePath: "/support/\(provider.rawValue)/\(name)", directoryHint: .isDirectory),
            isDefault: false
        )
    }

    static func made(
        _ identifier: String,
        label: String = "",
        at added: Date? = nil,
        provider: AgentKind = .claudeCode
    ) -> AgentAccountHome {
        AgentAccountHome(
            provider: provider,
            id: AgentAccountID(identifier),
            directory: URL(filePath: "/support/\(provider.rawValue)/\(identifier)", directoryHint: .isDirectory),
            isDefault: false,
            label: label,
            createdAt: added
        )
    }

    static var defaultClaude: AgentAccountHome { AgentAccountHome.defaultHome(for: .claudeCode, home: user)! }
    static var defaultCodex: AgentAccountHome { AgentAccountHome.defaultHome(for: .codex, home: user)! }
    static var work: AgentAccountHome { extra("work") }
    static var personal: AgentAccountHome { extra("personal") }
}
