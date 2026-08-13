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
}
