import Darwin
import Foundation

public enum ProcessLookup {
    private static let maxPathSize = 4096 // PROC_PIDPATHINFO_MAXSIZE

    /// Finds all running PIDs whose executable path matches `exactExecutablePath`
    /// and (optionally) whose process UID matches `expectedUID`.
    public static func findPIDs(exactExecutablePath: String, expectedUID: uid_t? = nil) -> [pid_t] {
        let estimatedCount = proc_listallpids(nil, 0)
        guard estimatedCount > 0 else { return [] }

        let capacity = Int(estimatedCount) + 32
        var pids = [pid_t](repeating: 0, count: capacity)
        let bufferBytes = Int32(capacity * MemoryLayout<pid_t>.size)
        let filledCount = pids.withUnsafeMutableBufferPointer { buffer in
            proc_listallpids(buffer.baseAddress, bufferBytes)
        }
        guard filledCount > 0 else { return [] }

        let actualCount = min(Int(filledCount), pids.count)
        var matched: [pid_t] = []
        for index in 0..<actualCount {
            let pid = pids[index]
            guard pid > 0 else { continue }
            if verifyProcess(pid: pid, exactExecutablePath: exactExecutablePath, expectedUID: expectedUID) {
                matched.append(pid)
            }
        }
        return matched
    }

    /// Re-verifies executable path and optional UID for a single PID immediately before signaling.
    public static func verifyProcess(pid: pid_t, exactExecutablePath: String, expectedUID: uid_t? = nil) -> Bool {
        var pathBuffer = [CChar](repeating: 0, count: maxPathSize)
        let length = proc_pidpath(pid, &pathBuffer, UInt32(pathBuffer.count))
        guard length > 0 else { return false }
        let bytes = pathBuffer.prefix(Int(length)).map { UInt8(bitPattern: $0) }
        guard String(decoding: bytes, as: UTF8.self) == exactExecutablePath else {
            return false
        }

        if let expectedUID {
            var bsdInfo = proc_bsdinfo()
            let size = Int32(MemoryLayout<proc_bsdinfo>.size)
            let ret = proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &bsdInfo, size)
            guard ret == size, bsdInfo.pbi_uid == expectedUID else {
                return false
            }
        }
        return true
    }

    /// Resolves the UID for a system user name (e.g. `_mdnsresponder`).
    public static func uid(forUsername name: String) -> uid_t? {
        guard let pw = name.withCString({ getpwnam($0) }) else { return nil }
        return pw.pointee.pw_uid
    }
}
