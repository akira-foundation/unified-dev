import Foundation
import Testing
@testable import Core

@Suite("The bridge stops serving a caller its answers cannot reach", .tags(.persistence), .scratchDirectory)
struct BridgeUnreachableCallerTests {
    private struct Bridge {
        let store: Store
        let server: BridgeServer
        let workspace: Workspace
        let hello: String

        init() async throws {
            store = try makeTestStore("bridge-unreachable")
            let repo = try await store.upsert(Repo(name: "billing", path: "/tmp/billing", defaultBranch: "main"))
            workspace = try await store.upsert(Workspace(
                repoID: repo.id,
                name: "original",
                branch: "unifieddev/original",
                path: "/tmp/billing-original",
                baseBranch: "main",
                origin: .user
            ))
            let session = try await store.upsert(Session(workspaceID: workspace.id, title: "First chat"))
            server = try BridgeServer(store: store)
            try server.start()
            let token = server.attach(session: session, workspace: workspace, shimPath: "/tmp/bridge").token
            let frame = BridgeHello(token: token, role: "workspace", shim: "test")
            hello = String(decoding: try JSONEncoder().encode(frame), as: UTF8.self)
        }

        var served: Int32? {
            OpenSocket.all(at: server.socketPath).first { !$0.isListening && !$0.isConnecting }?.descriptor
        }

        func connect() throws -> Int32 {
            var address = try UnixSocketAddress.make(path: server.socketPath)
            let caller = ClosedOnExecSocket.open(family: AF_UNIX)
            try #require(caller >= 0)
            let connected = UnixSocketAddress.withSocketAddress(&address) { Darwin.connect(caller, $0, $1) }
            try #require(connected == 0)
            return caller
        }

        func send(_ lines: [String], from caller: Int32) throws {
            let bytes = Array(lines.map { $0 + "\n" }.joined().utf8)
            let written = write(caller, bytes, bytes.count)
            try #require(written == bytes.count)
        }

        func rename(to name: String) -> String {
            #"{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"workspace_rename","#
                + #""arguments":{"name":"\#(name)"}}}"#
        }

        func stopAnswering() async throws {
            await waitUntil("the bridge accepts the caller") { served != nil }
            let accepted = try #require(served)
            try #require(fcntl(accepted, F_GETNOSIGPIPE) == 1)
            try #require(shutdown(accepted, SHUT_WR) == 0)
        }

        func nameOnceClosed() async throws -> String? {
            await waitUntil("the bridge closes the connection") { served == nil }
            try await Task.sleep(for: .milliseconds(200))
            return try await store.workspace(id: workspace.id)?.name
        }
    }

    @Test("a caller the welcome does not reach is not served", .timeLimit(.minutes(1)))
    func theWelcomeIsLost() async throws {
        let bridge = try await Bridge()
        defer { bridge.server.stop() }
        let caller = try bridge.connect()
        defer { close(caller) }

        try await bridge.stopAnswering()
        try bridge.send([bridge.hello, bridge.rename(to: "first")], from: caller)
        #expect(try await bridge.nameOnceClosed() == "original")
    }

    @Test("nothing is run after a reply that did not arrive", .timeLimit(.minutes(1)))
    func aReplyIsLost() async throws {
        let bridge = try await Bridge()
        defer { bridge.server.stop() }
        let caller = try bridge.connect()
        defer { close(caller) }

        try bridge.send([bridge.hello], from: caller)
        await waitUntil("the welcome arrives") {
            var welcome = [UInt8](repeating: 0, count: 1_024)
            return recv(caller, &welcome, welcome.count, MSG_DONTWAIT) > 0
        }
        try await bridge.stopAnswering()
        try bridge.send([bridge.rename(to: "first"), bridge.rename(to: "second")], from: caller)
        #expect(try await bridge.nameOnceClosed() == "first")
    }
}
