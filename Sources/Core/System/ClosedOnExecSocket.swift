import Foundation

enum ClosedOnExecSocket {
    static func open(family: Int32) -> Int32 {
        marked(socket(family, SOCK_STREAM, 0))
    }

    static func accept(on listener: Int32) -> Int32 {
        marked(Darwin.accept(listener, nil, nil))
    }

    private static func marked(_ descriptor: Int32) -> Int32 {
        guard descriptor >= 0 else { return descriptor }
        _ = fcntl(descriptor, F_SETFD, FD_CLOEXEC)
        return descriptor
    }
}
