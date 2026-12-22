import Foundation

@MainActor
enum MarkdownStreamStages {
    enum Stage: String, CaseIterable {
        case build
        case apply
        case edit
        case display
        case resize
        case textLayout
        case chrome
        case hosts
    }

    #if DEBUG
    static var tap: ((Stage, Double) -> Void)?
    #endif

    @discardableResult
    static func timed<Value>(_ stage: Stage, _ work: () -> Value) -> Value {
        #if DEBUG
        if let tap {
            let started = ProcessInfo.processInfo.systemUptime
            let value = work()
            tap(stage, ProcessInfo.processInfo.systemUptime - started)
            return value
        }
        #endif
        return work()
    }
}
