import Foundation
import Synchronization
import Testing
@testable import Core

@Suite("The bridge cuts a caller that breaks a limit and no other", .tags(.persistence), .scratchDirectory)
struct BridgeConnectionLimitsTests {
    private struct SlowTool: BridgeToolHandling {
        let tool = BridgeTool(name: "slow", description: "Takes a while.", inputSchema: BridgeTool.noArguments)
        let roles: Set<BridgeRole> = [.workspace]

        func call(_ request: MCPRequest, as identity: BridgeIdentity, store: Store) async -> BridgeToolResult {
            try? await Task.sleep(for: .milliseconds(1_500))
            return BridgeToolResult(text: "the owner answered")
        }
    }

    private struct Bridge {
        let server: BridgeServer
        let notes: AsyncStream<String>
        let hello: String

        init(_ limits: UnixSocketLimits) async throws {
            let store = try makeTestStore("bridge-limits")
            let repo = try await store.upsert(Repo(name: "billing", path: "/tmp/billing", defaultBranch: "main"))
            let workspace = try await store.upsert(Workspace(
                repoID: repo.id,
                name: "original",
                branch: "unifieddev/original",
                path: "/tmp/billing-original",
                baseBranch: "main",
                origin: .user
            ))
            let session = try await store.upsert(Session(workspaceID: workspace.id, title: "First chat"))
            let (notes, said) = AsyncStream.makeStream(of: String.self)
            self.notes = notes
            server = BridgeServer(
                store: store,
                socketPath: try BridgeSocketPath.derive(databasePath: store.path),
                toolbox: BridgeToolbox(handlers: [SlowTool()]),
                limits: limits,
                note: { said.yield($0) }
            )
            try server.start()
            let token = server.attach(session: session, workspace: workspace, shimPath: "/tmp/bridge").token
            let frame = BridgeHello(token: token, role: "workspace", shim: "test")
            hello = String(decoding: try JSONEncoder().encode(frame), as: UTF8.self)
        }

        func connect() throws -> UnixSocketConnection { try UnixSocketConnection.connect(to: server.socketPath) }

        func noteOfACut() async -> String? {
            for await note in notes where note.contains("closed the connection") { return note }
            return nil
        }
    }

    private static let slowCall = #"{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"slow"}}"#

    @Test("the bridge the app opens has every limit set")
    func theAppsBridge() throws {
        let limits = try BridgeServer(store: makeTestStore("bridge-limits-default")).limits
        #expect(limits == .served)
        #expect(limits.firstLine == .seconds(30))
        #expect(limits.write == .seconds(60))
        #expect(limits.lineBytes == 16 * 1_024 * 1_024)
        #expect(limits.queuedLines == 4_096)
        #expect(limits.queuedBytes == 64 * 1_024 * 1_024)
    }

    @Test("an agent at work outlasts every time limit, between turns and while a tool waits", .timeLimit(.minutes(1)))
    func anAgentAtWork() async throws {
        let bridge = try await Bridge(UnixSocketLimits(firstLine: .seconds(1), write: .seconds(1)))
        defer { bridge.server.stop() }
        let agent = try bridge.connect()
        defer { agent.close() }
        var replies = agent.lines.makeAsyncIterator()

        agent.writeLine(bridge.hello)
        #expect(await replies.next()?.contains("true") == true)
        try await Task.sleep(for: .milliseconds(1_500))
        agent.writeLine(Self.slowCall)
        #expect(await replies.next()?.contains("the owner answered") == true)
    }

    @Test("a caller cut for breaking a limit is noted and the others are still served",
          .timeLimit(.minutes(1)), arguments: ["", String(repeating: "a", count: 2_000)])
    func aCutCaller(said: String) async throws {
        let bridge = try await Bridge(UnixSocketLimits(firstLine: .seconds(2), lineBytes: 1_000))
        defer { bridge.server.stop() }
        let agent = try bridge.connect()
        defer { agent.close() }
        var replies = agent.lines.makeAsyncIterator()
        agent.writeLine(bridge.hello)
        #expect(await replies.next()?.contains("true") == true)

        let other = try bridge.connect()
        defer { other.close() }
        if !said.isEmpty { other.writeLine(said) }
        var ending = other.lines.makeAsyncIterator()
        #expect(await ending.next() == nil)
        #expect(await bridge.noteOfACut()?.contains("process \(getpid())") == true)

        agent.writeLine(Self.slowCall)
        #expect(await replies.next()?.contains("the owner answered") == true)
    }
}
