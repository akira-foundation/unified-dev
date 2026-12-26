import Foundation
import Testing
@testable import Core

struct TurnSnapshotReuseFixture {
    let repo: TempRepo
    let service: TurnCheckpointStore
    let session = SessionID.new()

    init(_ label: String) async throws {
        repo = try await TempRepo()
        try repo.write("kept.txt", "committed\n")
        try repo.write("gone.txt", "committed\n")
        try await repo.commit("Initial")
        service = TurnCheckpointStore(store: try makeTestStore(label))
    }

    func begin(_ startSeq: Int, counting tally: SpawnTally = Shell.spawnTally ?? SpawnTally()) async throws -> TurnCheckpoint {
        try await Shell.$spawnTally.withValue(tally) {
            try await service.begin(sessionID: session, cwd: repo.path, startSeq: startSeq)
        }
    }

    func finish(_ checkpoint: TurnCheckpoint, counting tally: SpawnTally = Shell.spawnTally ?? SpawnTally()) async throws -> TurnCheckpoint {
        try await Shell.$spawnTally.withValue(tally) {
            try await service.finish(id: checkpoint.id, sessionID: session, cwd: repo.path, endSeq: checkpoint.startSeq + 1)
        }
    }

    func completedTurn(_ startSeq: Int, writing file: String = "agent.txt") async throws -> TurnCheckpoint {
        let begun = try await begin(startSeq)
        try repo.write(file, "turn \(startSeq)\n")
        return try await finish(begun)
    }

    func tree(_ ref: String) async throws -> String {
        try await Shell.check("git", ["rev-parse", ref + "^{tree}"], cwd: repo.path).trimmed
    }

    func files(_ ref: String) async throws -> [String] {
        try await Shell.check("git", ["ls-tree", "-r", "--name-only", ref], cwd: repo.path).lines
    }

    func reuseFiles() throws -> [String] {
        try FileManager.default.contentsOfDirectory(atPath: repo.path + "/.git")
            .filter { $0.hasPrefix(SnapshotReuseCache.prefix) }
    }
}
