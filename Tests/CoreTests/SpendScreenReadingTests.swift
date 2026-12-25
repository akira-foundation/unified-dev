import Testing
@testable import Core

@Suite("What a photographed spend screen says")
struct SpendScreenReadingTests {
    @Test(arguments: [SpendLines.accountsNotRead, SpendLines.accountsFailed, SpendBoard.emptyLine])
    func aScreenThatSaysItsSentenceHasNoComplaint(_ sentence: String) {
        let read = "Spend\nBy account\n\(sentence)\n"
        #expect(SpendScreenReading.complaints(about: read, expecting: sentence, naming: []).isEmpty)
    }

    @Test func aSentenceSaidOnlyAboveTheAccountsIsAComplaint() {
        let read = "\(SpendBoard.emptyLine)\nBy project\n\(SpendBoard.emptyLine)\nBy account\n"
        #expect(SpendScreenReading.complaints(about: read, expecting: SpendBoard.emptyLine, naming: [])
            == ["the screen does not say \"\(SpendBoard.emptyLine)\""])
    }

    @Test func aScreenWithNoAccountsSectionIsAComplaint() {
        #expect(SpendScreenReading.complaints(
            about: SpendLines.accountsFailed, expecting: SpendLines.accountsFailed, naming: []
        ) == ["the screen has no \"By account\" section"])
    }

    @Test func aScreenThatLostItsSentenceIsAComplaint() {
        let found = SpendScreenReading.complaints(
            about: "Spend\nBy account", expecting: SpendLines.accountsNotRead, naming: []
        )
        #expect(found == ["the screen does not say \"\(SpendLines.accountsNotRead)\""])
    }

    @Test func aScreenThatSaysTheOtherStateIsAComplaintForBoth() {
        let found = SpendScreenReading.complaints(
            about: SpendLines.byAccount + SpendLines.accountsNotRead, expecting: SpendLines.accountsFailed, naming: []
        )
        #expect(found == [
            "the screen does not say \"\(SpendLines.accountsFailed)\"",
            "the screen says \"\(SpendLines.accountsNotRead)\"",
        ])
    }

    @Test func aScreenOfAccountsNamesEveryOneAndSaysNeitherState() {
        let accounts = ["ada@home.example", "ada@client.example"]
        let whole = "By account\n" + accounts.joined(separator: "\n")
        #expect(SpendScreenReading.complaints(about: whole, expecting: nil, naming: accounts).isEmpty)
        #expect(SpendScreenReading.complaints(about: "By account\n" + accounts[0], expecting: nil, naming: accounts)
            == ["the screen does not name ada@client.example"])
        #expect(SpendScreenReading.complaints(
            about: whole + SpendLines.accountsFailed, expecting: nil, naming: accounts
        ) == ["the screen says \"\(SpendLines.accountsFailed)\""])
    }

    @Test func lettersAReaderConfusesAreNotAComplaint() {
        #expect(SpendScreenReading.complaints(
            about: "By acc0unt\nada@c1ient . exampIe\nB0b", expecting: nil, naming: ["ada@client.example", "Bob"]
        ).isEmpty)
    }

    @Test func lookingForNothingIsAComplaint() {
        #expect(!SpendScreenReading.complaints(about: "By account", expecting: nil, naming: []).isEmpty)
    }
}
