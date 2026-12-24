import Foundation
import Core

extension AppModel {
    func openProfileToOthers(_ id: ProfileID) async -> String? {
        guard let store else { return ProfileBridgeSwitch.saveFailure }
        do {
            try await ProfileBridgeSwitch.save(true, profile: id, to: store)
            return nil
        } catch {
            return ProfileBridgeSwitch.saveFailure
        }
    }
}
