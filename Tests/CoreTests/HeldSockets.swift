import Darwin

enum HeldSockets {
    static func of(_ pid: pid_t) -> Set<Int32> {
        let stride = MemoryLayout<proc_fdinfo>.stride
        let needed = proc_pidinfo(pid, PROC_PIDLISTFDS, 0, nil, 0)
        guard needed > 0 else { return [] }
        var held = [proc_fdinfo](repeating: proc_fdinfo(), count: Int(needed) / stride + 64)
        let filled = held.withUnsafeMutableBytes { room in
            proc_pidinfo(pid, PROC_PIDLISTFDS, 0, room.baseAddress, Int32(room.count))
        }
        return Set(
            held.prefix(Int(max(0, filled)) / stride)
                .filter { $0.proc_fdtype == UInt32(PROX_FDTYPE_SOCKET) }
                .map(\.proc_fd)
        )
    }
}
