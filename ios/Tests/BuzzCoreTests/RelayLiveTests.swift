import XCTest
@testable import BuzzCore

/// Live smoke test against a real Buzz relay. Skipped unless `BUZZ_LIVE` is set
/// in the environment (it hits the network, so it never runs in a normal
/// suite). Run with:
///
///     TEST_RUNNER_BUZZ_LIVE=1 xcodebuild test -scheme BuzzCore \
///       -only-testing:BuzzCoreTests/RelayLiveTests \
///       -destination 'platform=iOS Simulator,name=iPhone 16'
///
/// It proves the native stack — `URLSessionWebSocketTask` + a Rust-signed
/// NIP-42 auth event — completes the handshake against production.
final class RelayLiveTests: XCTestCase {
    private let relayURL = URL(string: "wss://buzz.dgtlnet.com")!

    func testConnectsAndAuthenticatesAgainstLiveRelay() async throws {
        try XCTSkipUnless(
            ProcessInfo.processInfo.environment["BUZZ_LIVE"] != nil,
            "set BUZZ_LIVE=1 to run the live relay smoke test"
        )

        let identity = try BuzzIdentity.generate()
        let client = RelayClient(relayURL: relayURL, signer: BuzzSigner(secret: identity.secretHex))
        await client.start()
        await client.subscribe(id: "live-probe", filtersJSON: "[{\"kinds\":[39000],\"limit\":5}]")

        // Watch for any server response on our subscription for a few seconds.
        let sawResponse = await withTaskGroup(of: Bool.self) { group in
            let stream = client.events
            group.addTask {
                for await event in stream {
                    switch event {
                    case .event, .eose, .closed:
                        return true
                    }
                }
                return false
            }
            group.addTask {
                try? await Task.sleep(nanoseconds: 10_000_000_000)
                return false
            }
            let first = await group.next() ?? false
            group.cancelAll()
            return first
        }

        let state = await client.state
        await client.stop()

        XCTAssertTrue(
            state == .authenticated || state == .connected,
            "expected connected/authenticated against the live relay, got \(state)"
        )
        XCTAssertTrue(sawResponse, "expected a server frame (EVENT/EOSE/CLOSED) from the live relay")
    }

    func testDiscoversChannelsAfterJoining() async throws {
        try XCTSkipUnless(
            ProcessInfo.processInfo.environment["BUZZ_LIVE"] != nil,
            "set BUZZ_LIVE=1 to run the live relay smoke test"
        )
        let shareURL = "https://buzz.dgtlnet.com/invite/v2.DlIIG2we-4B-UEn6m2UhN-QE5ndYspit1LSUblg1e4c"
        let parsed = try XCTUnwrap(InviteClient.parse(shareURL: shareURL))
        let identity = try BuzzIdentity.generate()

        // Join first so the fresh key is a community member.
        _ = try await InviteClient(httpsBase: parsed.httpsBase).claim(code: parsed.code, identity: identity)

        let client = RelayClient(relayURL: parsed.relayURL, signer: BuzzSigner(secret: identity.secretHex))
        await client.start()
        await client.subscribe(id: "disc", filtersJSON: "[{\"kinds\":[39000]}]")

        // Collect channel-metadata events until EOSE (discovery is historical).
        let metas: [ChannelMeta] = await withTaskGroup(of: [ChannelMeta]?.self) { group in
            let stream = client.events
            group.addTask {
                var out: [ChannelMeta] = []
                for await event in stream {
                    switch event {
                    case .event(_, let json):
                        if let m = ChannelMeta(eventJSON: json) { out.append(m) }
                    case .eose:
                        return out
                    case .closed:
                        return out
                    }
                }
                return out
            }
            group.addTask {
                try? await Task.sleep(nanoseconds: 10_000_000_000)
                return nil
            }
            let first = await group.next() ?? nil
            group.cancelAll()
            return first ?? []
        }
        await client.stop()

        print("LIVE channels → \(metas.map { "#\($0.name)\($0.isOpen ? "" : " 🔒")" }.joined(separator: ", "))")
        XCTAssertFalse(metas.isEmpty, "expected at least one accessible channel after joining")
    }

    func testReadsMessagesFromAChannel() async throws {
        try XCTSkipUnless(
            ProcessInfo.processInfo.environment["BUZZ_LIVE"] != nil,
            "set BUZZ_LIVE=1 to run the live relay smoke test"
        )
        let shareURL = "https://buzz.dgtlnet.com/invite/v2.DlIIG2we-4B-UEn6m2UhN-QE5ndYspit1LSUblg1e4c"
        let parsed = try XCTUnwrap(InviteClient.parse(shareURL: shareURL))
        let identity = try BuzzIdentity.generate()
        _ = try await InviteClient(httpsBase: parsed.httpsBase).claim(code: parsed.code, identity: identity)

        let client = RelayClient(relayURL: parsed.relayURL, signer: BuzzSigner(secret: identity.secretHex))
        await client.start()

        // Discover, then read the first channel's messages.
        await client.subscribe(id: "disc", filtersJSON: "[{\"kinds\":[39000]}]")
        var channelID: String?
        var reachedEose = false
        var messages: [Message] = []

        outer: for await event in client.events {
            switch event {
            case .event(let sub, let json):
                if sub == "disc", channelID == nil, let m = ChannelMeta(eventJSON: json), m.isOpen {
                    channelID = m.id
                } else if sub == "msgs", let m = Message(eventJSON: json) {
                    messages.append(m)
                }
            case .eose(let sub):
                if sub == "disc" {
                    guard let id = channelID else { break outer } // no open channel to read
                    await client.subscribe(id: "msgs", filtersJSON: "[{\"kinds\":[9],\"#h\":[\"\(id)\"],\"limit\":50}]")
                } else if sub == "msgs" {
                    reachedEose = true
                    break outer
                }
            case .closed(let sub, let reason):
                XCTFail("subscription \(sub) closed: \(reason)")
                break outer
            }
        }
        await client.stop()

        print("LIVE messages → channel \(channelID ?? "?"): \(messages.count) message(s)")
        XCTAssertNotNil(channelID, "expected to discover a channel")
        XCTAssertTrue(reachedEose, "expected EOSE on the message subscription (read access granted)")
    }
}
