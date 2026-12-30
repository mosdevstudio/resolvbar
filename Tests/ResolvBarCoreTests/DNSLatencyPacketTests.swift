import Foundation
import Testing
@testable import ResolvBarCore

@Suite("DNSLatencyPacket")
struct DNSLatencyPacketTests {
    @Test func buildsValidRFC1035QueryPacket() {
        let packet = DNSLatencyTester.buildQueryPacket(domain: "example.com", transactionID: 0x1234)
        #expect(packet.count > 12)
        // Transaction ID
        #expect(packet[0] == 0x12)
        #expect(packet[1] == 0x34)
        // Flags: RD = 1 (0x0100)
        #expect(packet[2] == 0x01)
        #expect(packet[3] == 0x00)
        // QDCOUNT = 1
        #expect(packet[4] == 0x00)
        #expect(packet[5] == 0x01)
        // Ends with QTYPE A (0x0001) + QCLASS IN (0x0001)
        let suffix = Array(packet.suffix(4))
        #expect(suffix == [0x00, 0x01, 0x00, 0x01])
    }

    @Test func validatesDNSResponseHeader() {
        var validResponse = Data(count: 12)
        validResponse[0] = 0xAB
        validResponse[1] = 0xCD
        validResponse[2] = 0x81 // QR=1, RD=1
        validResponse[3] = 0x80 // RA=1, RCODE=0

        #expect(DNSLatencyTester.isValidResponse(validResponse, expectedTransactionID: 0xABCD))
        #expect(!DNSLatencyTester.isValidResponse(validResponse, expectedTransactionID: 0x1234))

        // QR=0 (query, not response)
        var notAResponse = validResponse
        notAResponse[2] = 0x01
        #expect(!DNSLatencyTester.isValidResponse(notAResponse, expectedTransactionID: 0xABCD))

        // Too short
        #expect(!DNSLatencyTester.isValidResponse(Data([0xAB, 0xCD]), expectedTransactionID: 0xABCD))

        // Non-zero-based Data slice must not crash
        let sliced = (Data([0xFF, 0xEE]) + validResponse).dropFirst(2)
        #expect(DNSLatencyTester.isValidResponse(sliced, expectedTransactionID: 0xABCD))
    }

    @Test func preCancelledLatencyMeasureReturnsNilWithoutHanging() async {
        let tester = DNSLatencyTester()
        let task = Task<Double?, Never> {
            await tester.measureLatency(serverIP: "1.1.1.1", timeout: .seconds(5))
        }
        task.cancel()
        let result = await task.value
        #expect(result == nil)
    }
}
