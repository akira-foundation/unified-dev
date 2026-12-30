@MainActor
public protocol SetupHeldChat {
    var isHeldBySetup: Bool { get }
    func drain() async
}

public enum SetupHeldDelivery {
    @MainActor
    public static func deliver(
        to chats: some Sequence<some SetupHeldChat>, thenWaking canvasComments: () async -> Void
    ) async {
        for chat in chats where chat.isHeldBySetup { await chat.drain() }
        await canvasComments()
    }
}
