import Foundation
import Observation
import Core

@MainActor
@Observable
final class SetupRunAlert {
    static let shared = SetupRunAlert()

    struct Request: Identifiable, Equatable {
        let id = UUID()
        var model: WorkspaceModel
        var question: SetupRunConfirmation.Question
        var scripts: ProjectScriptQuestion?

        static func == (lhs: Request, rhs: Request) -> Bool { lhs.id == rhs.id }
    }

    var request: Request?

    func ask(_ model: WorkspaceModel) {
        guard model.canRunSetup else { return }
        Task {
            let scripts = await model.setupScriptQuestion()
            if let scripts, !scripts.canBeApproved { return model.refuseSetupScript(scripts) }
            request = Request(
                model: model,
                question: SetupRunConfirmation.question(
                    hasRunSetup: model.hasRunSetup, isAgentMidTurn: model.isAgentMidTurn, scripts: scripts
                ),
                scripts: scripts
            )
        }
    }
}
