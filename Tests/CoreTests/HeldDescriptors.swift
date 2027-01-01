import Darwin

enum HeldDescriptors {
    static func all(of pid: pid_t) -> Set<Int32> {
        Set(listed(pid).map(\.proc_fd))
    }

    static func sockets(of pid: pid_t) -> Set<Int32> {
        held(by: pid, kind: PROX_FDTYPE_SOCKET)
    }

    static func pipes(of pid: pid_t) -> Set<Int32> {
        held(by: pid, kind: PROX_FDTYPE_PIPE)
    }

    private static func held(by pid: pid_t, kind: Int32) -> Set<Int32> {
        Set(listed(pid).filter { $0.proc_fdtype == UInt32(kind) }.map(\.proc_fd))
    }

    private static func listed(_ pid: pid_t) -> [proc_fdinfo] {
        let stride = MemoryLayout<proc_fdinfo>.stride
        let needed = proc_pidinfo(pid, PROC_PIDLISTFDS, 0, nil, 0)
        guard needed > 0 else { return [] }
        var held = [proc_fdinfo](repeating: proc_fdinfo(), count: Int(needed) / stride + 64)
        let filled = held.withUnsafeMutableBytes { room in
            proc_pidinfo(pid, PROC_PIDLISTFDS, 0, room.baseAddress, Int32(room.count))
        }
        return Array(held.prefix(Int(max(0, filled)) / stride))
    }
}
