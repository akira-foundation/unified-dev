import Testing
@testable import Core

@Suite("Sending what waited for the setup script")
@MainActor
struct SetupHeldDeliveryTests {
    private final class Chat: SetupHeldChat {
        private(set) var isHeldBySetup: Bool
        private(set) var drains = 0

        init(held: Bool) { isHeldBySetup = held }

        func drain() async {
            await Task.yield()
            drains += 1
            isHeldBySetup = false
        }
    }

    @Test("every chat setup held is sent, once, and no other chat is touched")
    func onlyWhatWasHeld() async {
        let chats = [Chat(held: true), Chat(held: false), Chat(held: true)]
        await SetupHeldDelivery.deliver(to: chats) {}
        await SetupHeldDelivery.deliver(to: chats) {}
        #expect(chats.map(\.drains) == [1, 0, 1])
    }

    @Test("canvas comments wake after the messages have gone, and wake when nothing was held")
    func commentsLast() async {
        let held = Chat(held: true)
        var drainsWhenWoken: [Int] = []
        await SetupHeldDelivery.deliver(to: [held]) { drainsWhenWoken.append(held.drains) }
        await SetupHeldDelivery.deliver(to: [Chat(held: false)]) { drainsWhenWoken.append(held.drains) }
        #expect(drainsWhenWoken == [1, 1])
    }
}
