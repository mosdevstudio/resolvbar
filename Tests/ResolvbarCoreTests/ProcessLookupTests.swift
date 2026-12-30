import Darwin
import Foundation
import Testing
@testable import ResolvbarHelperShared

@Suite("ProcessLookup")
struct ProcessLookupTests {
    @Test func findsCurrentProcessByExactExecutablePath() {
        let currentPID = getpid()
        var pathBuffer = [CChar](repeating: 0, count: Int(MAXPATHLEN))
        let length = proc_pidpath(currentPID, &pathBuffer, UInt32(pathBuffer.count))
        #expect(length > 0)
        let bytes = pathBuffer.prefix(Int(length)).map { UInt8(bitPattern: $0) }
        let currentPath = String(decoding: bytes, as: UTF8.self)

        let matched = ProcessLookup.findPIDs(exactExecutablePath: currentPath)
        #expect(matched.contains(currentPID))
        #expect(ProcessLookup.findPIDs(exactExecutablePath: "/nonexistent/binary/path").isEmpty)
    }
}
