import Foundation

struct InheritingChild {
    private static let program = "/bin/sleep"

    private let child: PseudoTerminalChild

    init(sleepingFor seconds: Int) throws {
        child = try PseudoTerminalChild([Self.program, String(seconds)])
    }

    var isRunningItsProgram: Bool { PseudoTerminalChild.program(of: child.pid) == Self.program }

    var sockets: Set<Int32> { HeldDescriptors.sockets(of: child.pid) }

    func stop() { child.stop() }
}
