import Darwin

public enum TerminalDescriptors {
    private static let firstPrivate = STDERR_FILENO + 1

    private static let withholding: pthread_key_t = {
        var key = pthread_key_t()
        pthread_key_create(&key, nil)
        return key
    }()

    private static let handler: Int32 = {
        _ = withholding
        return pthread_atfork(nil, nil) { TerminalDescriptors.closeOnExecInForkedChild() }
    }()

    public static func withheld<Result>(from launch: () throws -> Result) rethrows -> Result {
        _ = handler
        pthread_setspecific(withholding, UnsafeRawPointer(bitPattern: 1))
        defer { pthread_setspecific(withholding, nil) }
        return try launch()
    }

    private static func closeOnExecInForkedChild() {
        guard pthread_getspecific(withholding) != nil else { return }
        var descriptor = firstPrivate
        let limit = getdtablesize()
        while descriptor < limit {
            let flags = fcntl(descriptor, F_GETFD)
            if flags >= 0 { _ = fcntl(descriptor, F_SETFD, flags | FD_CLOEXEC) }
            descriptor += 1
        }
    }
}
