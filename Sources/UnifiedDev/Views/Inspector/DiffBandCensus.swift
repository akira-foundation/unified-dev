import SwiftUI

@MainActor
enum DiffBandCensus {
    static let hunk = "hunk"
    static let expander = "expander"
    static var live: [String: Int] = [:]
}

extension View {
    func countedAsLiveBand(_ kind: String) -> some View {
        #if DEBUG
        onAppear { DiffBandCensus.live[kind, default: 0] += 1 }
            .onDisappear { DiffBandCensus.live[kind, default: 0] -= 1 }
        #else
        self
        #endif
    }
}
