import XCTest
@testable import BuzzCore

/// In-memory ``RelayTransport`` for driving ``RelayClient`` without a relay.
final class MockTransport: RelayTransport, @unchecked Sendable {
    private let lock = NSLock()
    private var queue: [String] = []
    private var waiter: CheckedContinuation<String, Error>?
    private var sent: [String] = []
    private(set) var connectCount = 0
    /// When set, the next `receive()` with an empty queue throws (simulates a drop).
    var failNextReceive = false

    func connect() async throws {
        lock.lock(); connectCount += 1; lock.unlock()
    }

    func send(_ text: String) async throws {
        lock.lock(); sent.append(text); lock.unlock()
    }

    func receive() async throws -> String {
        lock.lock()
        if !queue.isEmpty {
            let f = queue.removeFirst(); lock.unlock(); return f
        }
        if failNextReceive {
            failNextReceive = false; lock.unlock()
            throw RelayClient.RelayError.notConnected
        }
        lock.unlock()
        return try await withCheckedThrowingContinuation { cont in
            lock.lock()
            if !queue.isEmpty {
                let f = queue.removeFirst(); lock.unlock(); cont.resume(returning: f)
            } else {
                waiter = cont; lock.unlock()
            }
        }
    }

    func close() {}

    /// Feed an inbound frame to the client.
    func push(_ frame: String) {
        lock.lock()
        if let w = waiter {
            waiter = nil; lock.unlock(); w.resume(returning: frame)
        } else {
            queue.append(frame); lock.unlock()
        }
    }

    func sentFrames() -> [String] {
        lock.lock(); defer { lock.unlock() }; return sent
    }
}

final class RelayClientTests: XCTestCase {
    private let relayURL = URL(string: "wss://relay.test")!

    private func makeClient(_ mock: MockTransport) throws -> RelayClient {
        let secret = try BuzzIdentity.generate().secretHex
        // The mock relay doesn't run NIP-42, so don't gate subscriptions on auth.
        return RelayClient(
            relayURL: relayURL,
            signer: BuzzSigner(secret: secret),
            requiresAuth: false,
            transportFactory: { _ in mock }
        )
    }

    /// Poll an async condition until true or a deadline.
    private func eventually(
        _ tries: Int = 60,
        sleepNs: UInt64 = 25_000_000,
        _ cond: () async -> Bool
    ) async -> Bool {
        for _ in 0..<tries {
            if await cond() { return true }
            try? await Task.sleep(nanoseconds: sleepNs)
        }
        return await cond()
    }

    /// Collect up to `count` subscription events (bounded by a timeout).
    private func collect(
        _ client: RelayClient,
        count: Int,
        timeout: TimeInterval = 2
    ) async -> [RelayClient.SubscriptionEvent] {
        let stream = client.events
        return await withTaskGroup(of: [RelayClient.SubscriptionEvent]?.self) { group in
            group.addTask {
                var out: [RelayClient.SubscriptionEvent] = []
                for await e in stream {
                    out.append(e)
                    if out.count >= count { return out }
                }
                return out
            }
            group.addTask {
                try? await Task.sleep(nanoseconds: UInt64(timeout * 1_000_000_000))
                return nil
            }
            let first = await group.next() ?? nil
            group.cancelAll()
            return first ?? []
        }
    }

    func testSubscribeSendsReqFrames() async throws {
        let mock = MockTransport()
        let client = try makeClient(mock)
        await client.start()
        await client.subscribe(id: "sub-a", filtersJSON: "[{\"kinds\":[9]}]")
        await client.subscribe(id: "sub-b", filtersJSON: "[{\"kinds\":[7]}]")

        let sawBoth = await eventually {
            let sent = mock.sentFrames()
            return sent.contains { $0.contains("\"REQ\"") && $0.contains("sub-a") }
                && sent.contains { $0.contains("\"REQ\"") && $0.contains("sub-b") }
        }
        XCTAssertTrue(sawBoth, "expected REQ frames for both subscriptions, got \(mock.sentFrames())")
        await client.stop()
    }

    func testMultiplexedEventAndEoseRouting() async throws {
        let mock = MockTransport()
        let client = try makeClient(mock)
        await client.start()
        await client.subscribe(id: "sub-a", filtersJSON: "[{\"kinds\":[9]}]")
        await client.subscribe(id: "sub-b", filtersJSON: "[{\"kinds\":[7]}]")

        mock.push("[\"EVENT\",\"sub-a\",{\"id\":\"a1\",\"content\":\"hi-a\"}]")
        mock.push("[\"EVENT\",\"sub-b\",{\"id\":\"b1\",\"content\":\"hi-b\"}]")
        mock.push("[\"EOSE\",\"sub-a\"]")

        let events = await collect(client, count: 3)
        XCTAssertEqual(events.count, 3)
        XCTAssertTrue(events.contains { if case .event(let s, let j) = $0 { return s == "sub-a" && j.contains("hi-a") } else { return false } })
        XCTAssertTrue(events.contains { if case .event(let s, let j) = $0 { return s == "sub-b" && j.contains("hi-b") } else { return false } })
        XCTAssertTrue(events.contains { if case .eose(let s) = $0 { return s == "sub-a" } else { return false } })
        await client.stop()
    }

    func testAuthChallengeIsAnsweredWithSignedEvent() async throws {
        let mock = MockTransport()
        let client = try makeClient(mock)
        await client.start()
        mock.push("[\"AUTH\",\"challenge-xyz\"]")

        let authed = await eventually {
            mock.sentFrames().contains { $0.contains("\"AUTH\"") && $0.contains("\"sig\"") }
        }
        XCTAssertTrue(authed, "expected a signed AUTH reply, got \(mock.sentFrames())")

        // The AUTH reply must be a valid signed event per the Rust core.
        let authFrame = mock.sentFrames().first { $0.contains("\"AUTH\"") && $0.contains("\"sig\"") }!
        let arr = try JSONSerialization.jsonObject(with: Data(authFrame.utf8)) as! [Any]
        let eventObj = arr[1] as! [String: Any]
        let eventJSON = String(data: try JSONSerialization.data(withJSONObject: eventObj), encoding: .utf8)!
        XCTAssertNoThrow(try BuzzCrypto.verify(eventJSON: eventJSON))
        await client.stop()
    }

    func testResubscribesAfterReconnect() async throws {
        let mock = MockTransport()
        let client = try makeClient(mock)
        await client.start()
        await client.subscribe(id: "sub-a", filtersJSON: "[{\"kinds\":[9]}]")

        _ = await eventually { mock.connectCount >= 1 && mock.sentFrames().contains { $0.contains("sub-a") } }

        // Simulate a dropped connection; the supervisor should reconnect and
        // replay the registered subscription.
        mock.failNextReceive = true
        mock.push("noop") // wake the receive loop so it observes the failure path

        let reconnected = await eventually(120) {
            mock.connectCount >= 2
                && mock.sentFrames().filter { $0.contains("\"REQ\"") && $0.contains("sub-a") }.count >= 2
        }
        XCTAssertTrue(reconnected, "expected reconnect + re-subscribe (connects=\(mock.connectCount))")
        await client.stop()
    }
}
