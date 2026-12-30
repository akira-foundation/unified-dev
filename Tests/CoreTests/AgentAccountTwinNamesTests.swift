import Foundation
import Testing
@testable import Core

@Suite("Agent account twin names")
struct AgentAccountTwinNamesTests {
    private let october = Date(timeIntervalSince1970: 1_793_000_000)
    private let locale = Locale(identifier: "en_GB")
    private let utc = TimeZone(identifier: "UTC")!

    private func titles(_ homes: [AgentAccountHome], email: String? = nil) -> [String] {
        let entries = homes.map {
            AgentAccountNames.Entry(home: $0, identity: AgentAccountIdentity(email: email))
        }
        return entries.map { AgentAccountNames.title(of: $0, among: entries, locale: locale, timeZone: utc) }
    }

    @Test func twoAccountsWithOneLabelAreToldApartByTheDayTheyWereCreated() {
        #expect(titles([
            AccountFixture.made("client-3f2a9b1c", label: "Client", at: october),
            AccountFixture.made("client-0b7d5e21", label: "Client", at: october.addingTimeInterval(200_000)),
        ]) == ["Client (created 26 Oct 2026)", "Client (created 28 Oct 2026)"])
    }

    @Test func twoAccountsCreatedOnOneDayAlsoSayTheTime() {
        let shown = titles([
            AccountFixture.made("client-3f2a9b1c", label: "Client", at: october),
            AccountFixture.made("client-0b7d5e21", label: "Client", at: october.addingTimeInterval(3_600)),
        ])

        #expect(shown.allSatisfy { $0.hasPrefix("Client (created 26 Oct 2026") })
        #expect(shown[0].hasSuffix("7:33)"))
        #expect(shown[1].hasSuffix("8:33)"))
    }

    @Test func twoAccountsNothingElseTellsApartAreNumbered() {
        #expect(titles([
            AccountFixture.made("client-3f2a9b1c", label: "Client", at: october),
            AccountFixture.made("client-0b7d5e21", label: "Client", at: october),
        ]) == ["Client (1)", "Client (2)"])
    }

    @Test func twinsByEmailWithOneLabelFallBackToTheDay() {
        #expect(titles([
            AccountFixture.made("client-3f2a9b1c", label: "Client", at: october),
            AccountFixture.made("client-0b7d5e21", label: "Client", at: october.addingTimeInterval(200_000)),
        ], email: "a@b.c") == ["a@b.c (created 26 Oct 2026)", "a@b.c (created 28 Oct 2026)"])
    }

    @Test func aLabelThatReadsDefaultDoesNotPassForTheDefaultAccount() {
        #expect(titles([
            AccountFixture.defaultClaude,
            AccountFixture.made("default-3f2a9b1c", label: "Default", at: october),
        ], email: "a@b.c") == ["a@b.c (default)", "a@b.c (created 26 Oct 2026)"])
    }

    @Test func aTitleNeverCarriesTheIdentifier() {
        let homes = [
            AccountFixture.made("client-3f2a9b1c"),
            AccountFixture.made("client-0b7d5e21"),
            AccountFixture.made("client-0b7d5e21-2"),
            AccountFixture.made("lab-77aa01cc", label: "Lab"),
        ]
        let shown = titles(homes) + homes.map { AgentAccountNames.spoken(of: $0, among: []) }

        #expect(shown == ["client (1)", "client (2)", "client (3)", "Lab", "client", "client", "client", "Lab"])
    }

    @Test func aFolderWithNoEndingOfOursKeepsItsWholeName() {
        #expect(titles([AccountFixture.made("client-work")]) == ["client-work"])
        #expect(titles([AccountFixture.made("3f2a9b1c")]) == ["3f2a9b1c"])
    }

    @Test func anIdentifierTheAppMakesReadsBackAsItsLabel() {
        let plan = AgentAccountCreation.plan(
            provider: .claudeCode, label: "Green Place", existing: [], support: URL(filePath: "/support")
        )

        #expect(titles([AccountFixture.made(plan.id.rawValue)]) == ["green-place"])
    }

    @Test func theDefaultAccountOutsideTheRosterIsNotNamedByItsFolder() {
        #expect(AgentAccountNames.spoken(of: AccountFixture.defaultClaude, among: []) == "the default account")
    }

    @Test func aSavedAccountKnowsWhenItWasCreated() {
        let row = AgentAccountRow(
            id: AgentAccountID("client-3f2a9b1c"), provider: .claudeCode, directory: "/support/client", createdAt: october
        )

        #expect(AgentAccountHome(row).createdAt == october)
    }

    @Test func theCreationDateNeverMakesOneAccountTwo() {
        let written = AccountFixture.made("client-3f2a9b1c", label: "Client", at: october)
        let readBack = AccountFixture.made("client-3f2a9b1c", label: "Client", at: october.addingTimeInterval(0.000_000_2))

        #expect(written.createdAt != readBack.createdAt)
        #expect(written == readBack)
        #expect(Set([written, readBack]).count == 1)
        #expect(written != AccountFixture.made("client-0b7d5e21", label: "Client", at: october))
        #expect(written != AccountFixture.made("client-3f2a9b1c", label: "Night", at: october))
    }
}
