import Darwin
import Foundation

public enum ProcessSignal {
    /// Sends `signal` to the processes of this user with that name, but only to those that handle it: a program that does not
    /// would end.
    public static func send(_ signal: Int32, toProcessesNamed name: String) {
        for process in processes() where process.name.caseInsensitiveCompare(name) == .orderedSame && process.handled & bit(signal) != 0 {
            kill(process.pid, signal)
        }
    }

    static func handles(_ signal: Int32, pid: pid_t) -> Bool {
        processes().contains { $0.pid == pid && $0.handled & bit(signal) != 0 }
    }

    private static func bit(_ signal: Int32) -> UInt32 { 1 << UInt32(signal - 1) }

    /// `handled` has the signals that the process catches or ignores (a program that waits for one with a dispatch source ignores it).
    private static func processes() -> [(pid: pid_t, name: String, handled: UInt32)] {
        var mib = [CTL_KERN, KERN_PROC, KERN_PROC_UID, Int32(bitPattern: getuid())]
        var size = 0
        guard sysctl(&mib, 4, nil, &size, nil, 0) == 0 else { return [] }
        // Some room for the processes that start between the two calls.
        size += 32 * MemoryLayout<kinfo_proc>.stride
        var list = [kinfo_proc](repeating: kinfo_proc(), count: size / MemoryLayout<kinfo_proc>.stride)
        guard sysctl(&mib, 4, &list, &size, nil, 0) == 0 else { return [] }
        return list.prefix(size / MemoryLayout<kinfo_proc>.stride).map { info in
            let process = info.kp_proc
            let name = withUnsafeBytes(of: process.p_comm) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
            return (process.p_pid, name, process.p_sigcatch | process.p_sigignore)
        }
    }
}
