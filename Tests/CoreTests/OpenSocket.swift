import Foundation

struct OpenSocket {
    let descriptor: Int32
    let isListening: Bool
    let isConnecting: Bool

    var closesOnExec: Bool { fcntl(descriptor, F_GETFD) & FD_CLOEXEC != 0 }

    static func all(at path: String) -> [OpenSocket] {
        HeldDescriptors.sockets(of: getpid()).compactMap { descriptor in
            let isBoundHere = name(of: descriptor, reading: getsockname) == path
            let isConnecting = name(of: descriptor, reading: getpeername) == path
            guard isBoundHere || isConnecting else { return nil }
            var peer = sockaddr_storage()
            var length = socklen_t(MemoryLayout<sockaddr_storage>.size)
            let hasPeer = withUnsafeMutablePointer(to: &peer) { pointer in
                pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { getpeername(descriptor, $0, &length) == 0 }
            }
            return OpenSocket(descriptor: descriptor, isListening: !hasPeer, isConnecting: isConnecting)
        }
    }

    private static func name(
        of descriptor: Int32,
        reading read: (Int32, UnsafeMutablePointer<sockaddr>?, UnsafeMutablePointer<socklen_t>?) -> Int32
    ) -> String? {
        var address = sockaddr_un()
        var length = socklen_t(MemoryLayout<sockaddr_un>.size)
        let answered = withUnsafeMutablePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { read(descriptor, $0, &length) }
        }
        guard answered == 0, address.sun_family == sa_family_t(AF_UNIX) else { return nil }
        return withUnsafeBytes(of: &address.sun_path) { bytes in
            String(decoding: bytes.prefix { $0 != 0 }, as: UTF8.self)
        }
    }
}
