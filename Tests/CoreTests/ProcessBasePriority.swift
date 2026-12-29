import Darwin

enum ProcessBasePriority {
    static func of(_ pid: pid_t) -> Int? {
        var thread: UInt64 = 0
        let handleSize = Int32(MemoryLayout<UInt64>.size)
        guard proc_pidinfo(pid, PROC_PIDLISTTHREADS, 0, &thread, handleSize) == handleSize else { return nil }

        var info = proc_threadinfo()
        let infoSize = Int32(MemoryLayout<proc_threadinfo>.size)
        guard proc_pidinfo(pid, PROC_PIDTHREADINFO, thread, &info, infoSize) == infoSize else { return nil }
        return Int(info.pth_priority)
    }
}
