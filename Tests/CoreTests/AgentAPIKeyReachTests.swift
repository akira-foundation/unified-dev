import Testing
@testable import Core

@Suite("Which API key reaches the agent")
struct AgentAPIKeyReachTests {
    @Test("an API key the launch clears is not one the agent signs in with")
    func aClearedKeyDoesNotReachTheAgent() {
        #expect(!AgentAccountEnvironment.reachesTheAgent("XAI_API_KEY", in: ["XAI_API_KEY": "xai-test"]))
        #expect(!AgentAccountEnvironment.reachesTheAgent("ANTHROPIC_API_KEY", in: ["ANTHROPIC_API_KEY": "sk-test"]))
    }

    @Test("a variable the launch keeps counts only when it holds a value")
    func aKeptVariableCountsWhenSet() {
        #expect(AgentAccountEnvironment.reachesTheAgent("ANTHROPIC_MODEL", in: ["ANTHROPIC_MODEL": "sonnet"]))
        #expect(!AgentAccountEnvironment.reachesTheAgent("ANTHROPIC_MODEL", in: ["ANTHROPIC_MODEL": ""]))
        #expect(!AgentAccountEnvironment.reachesTheAgent("ANTHROPIC_MODEL", in: [:]))
    }
}
