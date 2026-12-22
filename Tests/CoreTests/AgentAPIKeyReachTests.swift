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
        #expect(AgentAccountEnvironment.reachesTheAgent("CLAUDE_CONFIG_DIR", in: ["CLAUDE_CONFIG_DIR": "/a"]))
    }

    @Test("Settings counts neither cleared key as the login of Claude or Grok")
    func theCatalogReadsTheKeysThroughTheStrip() {
        let environment = ["ANTHROPIC_API_KEY": "sk-test", "XAI_API_KEY": "xai-test"]
        for kind in AgentKind.allCases {
            #expect(!AgentCatalog.apiKeyReachesTheAgent(kind, in: environment), "\(kind) counted a cleared key")
        }
    }
}
