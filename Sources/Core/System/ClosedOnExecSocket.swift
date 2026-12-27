import Foundation

enum ClosedOnExecSocket {
    static func open(family: Int32) -> Int32 {
        let descriptor = marked(socket(family, SOCK_STREAM, 0))
        guard descriptor >= 0, !failsWritesQuietly(descriptor) else { return descriptor }
        let code = errno
        close(descriptor)
        errno = code
        return -1
    }

    static func accept(on listener: Int32) -> Int32 {
        marked(Darwin.accept(listener, nil, nil))
    }

    static func failsWritesQuietly(_ descriptor: Int32) -> Bool {
        fcntl(descriptor, F_GETNOSIGPIPE) == 1 || fcntl(descriptor, F_SETNOSIGPIPE, 1) == 0
    }

    private static func marked(_ descriptor: Int32) -> Int32 {
        guard descriptor >= 0 else { return descriptor }
        _ = fcntl(descriptor, F_SETFD, FD_CLOEXEC)
        return descriptor
    }
}
