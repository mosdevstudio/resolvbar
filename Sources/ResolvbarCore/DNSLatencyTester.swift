import Foundation
import Network

public struct DNSLatencyTester: Sendable {
    public init() {}

    public static func buildQueryPacket(domain: String, transactionID: UInt16) -> Data {
        var packet = Data()
        packet.reserveCapacity(32)

        // 12-byte RFC 1035 DNS Header
        packet.append(UInt8((transactionID >> 8) & 0xFF))
        packet.append(UInt8(transactionID & 0xFF))
        packet.append(contentsOf: [0x01, 0x00]) // Flags: standard query, RD=1
        packet.append(contentsOf: [0x00, 0x01]) // QDCOUNT = 1
        packet.append(contentsOf: [0x00, 0x00]) // ANCOUNT = 0
        packet.append(contentsOf: [0x00, 0x00]) // NSCOUNT = 0
        packet.append(contentsOf: [0x00, 0x00]) // ARCOUNT = 0

        // QNAME
        for label in domain.split(separator: ".") {
            let bytes = Array(label.utf8)
            packet.append(UInt8(bytes.count))
            packet.append(contentsOf: bytes)
        }
        packet.append(0x00) // Root terminator

        // QTYPE = A (1), QCLASS = IN (1)
        packet.append(contentsOf: [0x00, 0x01, 0x00, 0x01])
        return packet
    }

    public static func isValidResponse(_ data: Data, expectedTransactionID: UInt16) -> Bool {
        guard data.count >= 12 else { return false }
        let start = data.startIndex
        let receivedID = (UInt16(data[start]) << 8) | UInt16(data[data.index(start, offsetBy: 1)])
        guard receivedID == expectedTransactionID else { return false }
        let isResponse = (data[data.index(start, offsetBy: 2)] & 0x80) != 0
        return isResponse
    }

    public func measureLatency(
        serverIP: String,
        queryDomain: String = "example.com",
        timeout: Duration = .seconds(2)
    ) async -> Double? {
        let transactionID = UInt16.random(in: 1...UInt16.max)
        let queryPacket = Self.buildQueryPacket(domain: queryDomain, transactionID: transactionID)

        guard let port = NWEndpoint.Port(rawValue: 53) else { return nil }
        let host = NWEndpoint.Host(serverIP)
        let connection = NWConnection(host: host, port: port, using: .udp)
        let queue = DispatchQueue(label: "com.resolvbar.latency.\(transactionID)", qos: .userInitiated)

        return await withTaskGroup(of: Double?.self) { group in
            group.addTask {
                await self.performUDPQuery(
                    connection: connection,
                    queue: queue,
                    packet: queryPacket,
                    transactionID: transactionID
                )
            }
            group.addTask {
                try? await Task.sleep(for: timeout)
                return nil
            }

            let first = await group.next() ?? nil
            connection.cancel()
            group.cancelAll()
            return first
        }
    }

    /// Measures a profile's latency, trying IPv4 first and automatically falling back to IPv6
    /// when IPv4 is unavailable or times out (e.g. IPv6-only networks).
    public func measureProfileLatency(
        ipv4Servers: [String],
        ipv6Servers: [String],
        timeout: Duration = .seconds(2)
    ) async -> (milliseconds: Double, usedIPv6: Bool)? {
        if let v4 = ipv4Servers.first {
            if let ms = await measureLatency(serverIP: v4, timeout: timeout) {
                return (ms, false)
            }
        }
        if let v6 = ipv6Servers.first {
            if let ms = await measureLatency(serverIP: v6, timeout: timeout) {
                return (ms, true)
            }
        }
        return nil
    }

    /// Probes the given list of DNS servers and returns `true` as soon as one responds to a UDP DNS query.
    public func isAnyServerReachable(
        servers: [String],
        timeout: Duration = .milliseconds(1500)
    ) async -> Bool {
        guard !servers.isEmpty else { return true }
        let targets = Array(servers.prefix(4))
        return await withTaskGroup(of: Bool.self) { group in
            for server in targets {
                group.addTask {
                    await self.measureLatency(serverIP: server, timeout: timeout) != nil
                }
            }
            for await reachable in group {
                if reachable {
                    group.cancelAll()
                    return true
                }
            }
            return false
        }
    }

    public func benchmark(profiles: [DNSProfile]) async -> [UUID: LatencyResult] {
        await withTaskGroup(of: LatencyResult.self) { group in
            for profile in profiles {
                guard !profile.ipv4Servers.isEmpty || !profile.ipv6Servers.isEmpty else {
                    continue
                }
                let profileID = profile.id
                let v4 = profile.ipv4Servers
                let v6 = profile.ipv6Servers
                group.addTask {
                    if let measured = await self.measureProfileLatency(ipv4Servers: v4, ipv6Servers: v6) {
                        return LatencyResult(
                            profileID: profileID,
                            milliseconds: measured.milliseconds,
                            failed: false,
                            usedIPv6: measured.usedIPv6
                        )
                    }
                    return LatencyResult(profileID: profileID, milliseconds: nil, failed: true, usedIPv6: false)
                }
            }

            var results: [UUID: LatencyResult] = [:]
            for await result in group {
                results[result.profileID] = result
            }
            return results
        }
    }

    private func performUDPQuery(
        connection: NWConnection,
        queue: DispatchQueue,
        packet: Data,
        transactionID: UInt16
    ) async -> Double? {
        if Task.isCancelled { return nil }
        let gate = LatencyContinuationGate()

        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                gate.install(continuation)
                if Task.isCancelled {
                    connection.cancel()
                    gate.resume(returning: nil)
                    return
                }
                let clock = ContinuousClock()

                connection.stateUpdateHandler = { state in
                    switch state {
                    case .ready:
                        let started = clock.now
                        connection.send(content: packet, completion: .contentProcessed { sendError in
                            if sendError != nil {
                                connection.stateUpdateHandler = nil
                                gate.resume(returning: nil)
                                return
                            }
                            connection.receiveMessage { content, _, _, recvError in
                                connection.stateUpdateHandler = nil
                                guard recvError == nil,
                                      let data = content,
                                      Self.isValidResponse(data, expectedTransactionID: transactionID) else {
                                    gate.resume(returning: nil)
                                    return
                                }
                                let elapsed = started.duration(to: clock.now)
                                let ms = Double(elapsed.components.seconds) * 1000.0
                                    + Double(elapsed.components.attoseconds) / 1e15
                                gate.resume(returning: ms)
                            }
                        })
                    case .failed, .cancelled:
                        connection.stateUpdateHandler = nil
                        gate.resume(returning: nil)
                    default:
                        break
                    }
                }

                connection.start(queue: queue)
            }
        } onCancel: {
            connection.cancel()
            gate.resume(returning: nil)
        }
    }
}

private final class LatencyContinuationGate: @unchecked Sendable {
    // Safety invariant: `lock` exclusively guards `continuation` and `resolved`, ensuring exactly-once resume
    // even if cancellation races before `install(_:)`.
    private let lock = NSLock()
    private var continuation: CheckedContinuation<Double?, Never>?
    private var resolved = false
    private var pendingValue: Double??

    func install(_ cont: CheckedContinuation<Double?, Never>) {
        lock.lock()
        if resolved {
            let value = pendingValue ?? nil
            lock.unlock()
            cont.resume(returning: value)
        } else {
            continuation = cont
            lock.unlock()
        }
    }

    func resume(returning value: Double?) {
        lock.lock()
        guard !resolved else {
            lock.unlock()
            return
        }
        resolved = true
        let cont = continuation
        continuation = nil
        if cont == nil {
            pendingValue = value
        }
        lock.unlock()
        cont?.resume(returning: value)
    }
}
