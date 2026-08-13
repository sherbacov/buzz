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

    func testProfilesHavePicturesOrNot() async throws {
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
        await client.subscribe(id: "disc", filtersJSON: "[{\"kinds\":[39000]}]")

        // Discover a channel, read its messages, then fetch author profiles.
        // Bounded overall by a timeout so it never hangs.
        await withTaskGroup(of: Void.self) { group in
            group.addTask {
                var channelID: String?
                var authors = Set<String>()
                var profilesSubscribed = false
                var names: [String] = []
                for await event in client.events {
                    switch event {
                    case .event(let sub, let json):
                        if sub == "disc" {
                            if let m = ChannelMeta(eventJSON: json) {
                                names.append(m.name)
                                if channelID == nil, m.name == "general" { channelID = m.id }
                            }
                        } else if sub == "msgs", let m = Message(eventJSON: json) {
                            authors.insert(m.pubkey)
                        } else if sub == "profiles" {
                            let p = Profile(eventJSON: json)
                            print("DIAG PROFILE name=\(p?.name ?? "?") picture=\(p?.pictureURL ?? "nil")")
                            print("DIAG RAW \(json.prefix(500))")
                        }
                    case .eose(let sub):
                        if sub == "disc" {
                            print("DIAG disc eose: channels=\(names) generalID=\(channelID ?? "nil")")
                            if let id = channelID {
                                await client.subscribe(id: "msgs", filtersJSON: "[{\"kinds\":[9],\"#h\":[\"\(id)\"],\"limit\":50}]")
                            } else { return }
                        } else if sub == "msgs" {
                            print("DIAG msgs eose: authors=\(authors.count)")
                            if !profilesSubscribed, !authors.isEmpty {
                                profilesSubscribed = true
                                let list = authors.map { "\"\($0)\"" }.joined(separator: ",")
                                await client.subscribe(id: "profiles", filtersJSON: "[{\"kinds\":[0],\"authors\":[\(list)]}]")
                            } else { return }
                        } else if sub == "profiles" {
                            print("DIAG profiles eose")
                            return
                        }
                    case .closed(let sub, let reason):
                        print("DIAG closed \(sub): \(reason)")
                    }
                }
            }
            group.addTask {
                try? await Task.sleep(nanoseconds: 12_000_000_000)
            }
            await group.next()
            group.cancelAll()
        }
        await client.stop()
    }

    func testDiscoversAgents() async throws {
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
        await client.subscribe(id: "disc", filtersJSON: "[{\"kinds\":[39000]}]")

        var devRageID: String?
        _ = await withTaskGroup(of: Void.self) { group in
            group.addTask {
                for await event in client.events {
                    switch event {
                    case .event(let sub, let json):
                        if sub == "disc", devRageID == nil, let m = ChannelMeta(eventJSON: json), m.name == "dev-rage" {
                            devRageID = m.id
                        } else if sub == "members" {
                            // Parse kind:39002 p-tags with roles.
                            if let data = json.data(using: .utf8),
                               let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                               let tags = obj["tags"] as? [[String]] {
                                for tag in tags where tag.first == "p" && tag.count >= 2 {
                                    let role = tag.count >= 4 ? tag[3] : "member"
                                    print("MEMBER \(String(tag[1].prefix(8))) role=\(role)")
                                }
                            }
                        }
                    case .eose(let sub):
                        if sub == "disc", let id = devRageID {
                            await client.subscribe(id: "members", filtersJSON: "[{\"kinds\":[39002],\"#h\":[\"\(id)\"]}]")
                        } else if sub == "members" {
                            return
                        }
                    default: break
                    }
                }
            }
            group.addTask { try? await Task.sleep(nanoseconds: 10_000_000_000) }
            await group.next()
            group.cancelAll()
        }
        await client.stop()
    }
}
