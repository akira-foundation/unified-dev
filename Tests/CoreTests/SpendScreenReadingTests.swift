import Testing
@testable import Core

@Suite("What a photographed spend screen says")
struct SpendScreenReadingTests {
    @Test(arguments: [SpendLines.accountsNotRead, SpendLines.accountsFailed, SpendBoard.emptyLine])
    func aScreenThatSaysItsSentenceHasNoComplaint(_ sentence: String) {
        let read = "Spend\nBy account\n\(sentence)\n"
        #expect(SpendScreenReading.complaints(about: read, expecting: sentence, naming: []).isEmpty)
    }

    @Test func aScreenThatLostItsSentenceIsAComplaint() {
        let found = SpendScreenReading.complaints(
            about: "Spend\nBy account", expecting: SpendLines.accountsNotRead, naming: []
        )
        #expect(found == ["the screen does not say \"\(SpendLines.accountsNotRead)\""])
    }

    @Test func aScreenThatSaysTheOtherStateIsAComplaintForBoth() {
        let found = SpendScreenReading.complaints(
            about: SpendLines.accountsNotRead, expecting: SpendLines.accountsFailed, naming: []
        )
        #expect(found == [
            "the screen does not say \"\(SpendLines.accountsFailed)\"",
            "the screen says \"\(SpendLines.accountsNotRead)\"",
        ])
    }

    @Test func aScreenOfAccountsNamesEveryOneAndSaysNeitherState() {
        let accounts = ["ada@home.example", "ada@client.example"]
        let whole = accounts.joined(separator: "\n")
        #expect(SpendScreenReading.complaints(about: whole, expecting: nil, naming: accounts).isEmpty)
        #expect(SpendScreenReading.complaints(about: accounts[0], expecting: nil, naming: accounts)
            == ["the screen does not name ada@client.example"])
        #expect(SpendScreenReading.complaints(
            about: whole + SpendLines.accountsFailed, expecting: nil, naming: accounts
        ) == ["the screen says \"\(SpendLines.accountsFailed)\""])
    }

    @Test func lettersAReaderConfusesAreNotAComplaint() {
        #expect(SpendScreenReading.complaints(
            about: "ada@c1ient . examp1e", expecting: nil, naming: ["ada@client.example"]
        ).isEmpty)
    }

    @Test func lookingForNothingIsAComplaint() {
        #expect(!SpendScreenReading.complaints(about: "Spend", expecting: nil, naming: []).isEmpty)
    }
}
