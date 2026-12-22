import Foundation
import Testing
@testable import Core

@Suite("Codex command exit")
struct CodexCommandExitTests {
    private func completed(status: String, exitCode: Int) throws -> CodexEvent {
        let params = #"""
        {"threadId":"t","turnId":"u","item":{"type":"commandExecution","id":"exec-1",
         "command":"/bin/zsh -lc 'swift test'","status":"\#(status)","exitCode":\#(exitCode),
         "aggregatedOutput":"done"}}
        """#
        let json = try JSONDecoder().decode(JSONValue.self, from: Data(params.utf8))
        return CodexEvent.decode(CodexServerNotification(method: "item/completed", params: json))
    }

    private func result(status: String, exitCode: Int) throws -> AgentToolResult? {
        var translation = CodexTranslation()
        return translation.translate(try completed(status: status, exitCode: exitCode)).compactMap { event in
            if case .toolResult(let result) = event { return result }
            return nil
        }.first
    }

    @Test("a command Codex calls completed is still an error when it exited non-zero")
    func completedWithFailingExit() throws {
        #expect(try #require(try result(status: "completed", exitCode: 1)).isError)
        #expect(try #require(try result(status: "completed", exitCode: 0)).isError == false)
    }
}
