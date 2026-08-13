import Foundation

/// A native NIP-01 / NIP-42 relay client and subscription manager built on a
/// pluggable ``RelayTransport`` (production: `URLSessionWebSocketTask`).
///
/// This is the "socket lifecycle lives in Swift" half of the architecture — the
/// Rust core signs/verifies bytes, this owns the connection. It covers what the
/// Flutter `relay_session.dart` provides:
///
/// - a reconnect supervisor with exponential backoff,
/// - a subscription registry that is **re-established after every reconnect**,
/// - multiplexed `REQ` routing (many concurrent subscriptions),
/// - per-subscription `EOSE` (stored → live boundary),
/// - lazy NIP-42 auth: when the relay issues an `AUTH` challenge we sign it
///   with the Rust core and re-send subscriptions (so p-gated reads succeed).
///
/// Inbound activity is delivered as an ``AsyncStream`` of ``SubscriptionEvent``.
public actor RelayClient {
    public enum State: Sendable, Equatable {
        case disconnected
        case connecting
        case connected
        case authenticated
    }

    public enum RelayError: Error, Equatable {
        case notConnected
        case encoding
    }

    /// One inbound occurrence on a live subscription.
    public enum SubscriptionEvent: Sendable, Equatable {
        /// A stored or live event arrived (`eventJSON` is the full signed event).
        case event(subscriptionID: String, eventJSON: String)
        /// End of stored events for a subscription — the live tail begins now.
        case eose(subscriptionID: String)
        /// The relay closed a subscription (`reason` may be empty).
        case closed(subscriptionID: String, reason: String)
    }

    private let url: URL
    private let signer: BuzzSigner
    private let requiresAuth: Bool
    private let makeTransport: @Sendable (URL) -> RelayTransport

    private var transport: RelayTransport?
    private var supervisor: Task<Void, Never>?
    private var isStopped = false
    private var backoff = Backoff()

    /// Registered subscriptions (`id → filters JSON`), replayed on reconnect.
    private var subscriptions: [String: String] = [:]

    public private(set) var state: State = .disconnected

    private let stream: AsyncStream<SubscriptionEvent>
    private let continuation: AsyncStream<SubscriptionEvent>.Continuation

    /// The single stream of inbound subscription activity. Consume it once
    /// (e.g. from a channel/timeline coordinator).
    public nonisolated var events: AsyncStream<SubscriptionEvent> { stream }

    /// - Parameters:
    ///   - relayURL: the relay websocket URL (`wss://…`).
    ///   - signer: identity used to answer NIP-42 challenges.
    ///   - transportFactory: injectable for tests; defaults to the URLSession
    ///     websocket transport.
    /// - Parameters:
    ///   - requiresAuth: when `true` (the Buzz relay), subscriptions are held
    ///     until the NIP-42 handshake completes — the relay `CLOSED`s any REQ
    ///     sent before auth. Set `false` for relays that don't gate reads.
    public init(
        relayURL: URL,
        signer: BuzzSigner,
        requiresAuth: Bool = true,
        transportFactory: @escaping @Sendable (URL) -> RelayTransport = { URLSessionWebSocketTransport(url: $0) }
    ) {
        self.url = relayURL
        self.signer = signer
        self.requiresAuth = requiresAuth
        self.makeTransport = transportFactory
        (self.stream, self.continuation) = AsyncStream.makeStream()
    }

    /// Whether we may send subscriptions in the current state.
    private var canSubscribeNow: Bool {
        requiresAuth ? state == .authenticated : (state == .connected || state == .authenticated)
    }

    // MARK: - Lifecycle

    /// Start the connection supervisor. Idempotent.
    public func start() {
        guard supervisor == nil else { return }
        isStopped = false
        supervisor = Task { await self.superviseLoop() }
    }

    /// Stop reconnecting and tear down the socket.
    public func stop() {
        isStopped = true
        supervisor?.cancel()
        supervisor = nil
        transport?.close()
        transport = nil
        state = .disconnected
    }

    // MARK: - Subscriptions

    /// Open (or replace) a subscription. `filtersJSON` is a JSON array of
    /// NIP-01 filter objects, e.g. `[{"kinds":[9],"#h":["<uuid>"]}]`.
    ///
    /// The subscription is remembered and automatically re-sent after any
    /// reconnect + re-auth.
    public func subscribe(id: String, filtersJSON: String) async {
        subscriptions[id] = filtersJSON
        if canSubscribeNow {
            await sendReq(id: id, filtersJSON: filtersJSON)
        }
    }

    /// Close and forget a subscription.
    public func close(id: String) async {
        subscriptions.removeValue(forKey: id)
        await sendFrame(["CLOSE", id])
    }

    /// Publish a signed event (JSON produced by ``BuzzSigner``).
    public func publish(eventJSON: String) async throws {
        guard let event = try? jsonObject(eventJSON) else { throw RelayError.encoding }
        await sendFrame(["EVENT", event])
    }

    // MARK: - Supervisor

    private func superviseLoop() async {
        while !isStopped {
            do {
                let t = makeTransport(url)
                transport = t
                state = .connecting
                try await t.connect()
                state = .connected
                backoff.reset()
                // For auth-gated relays, wait for the AUTH handshake before
                // subscribing; authenticate() replays them. Otherwise send now.
                if !requiresAuth {
                    await resendSubscriptions()
                }

                while !isStopped {
                    let text = try await t.receive()
                    await handle(text)
                }
            } catch {
                transport?.close()
                transport = nil
                state = .disconnected
                if isStopped { break }
                try? await Task.sleep(nanoseconds: backoff.nextNanos())
            }
        }
    }

    private func resendSubscriptions() async {
        for (id, filters) in subscriptions {
            await sendReq(id: id, filtersJSON: filters)
        }
    }

    // MARK: - Inbound frames

    private func handle(_ text: String) async {
        guard let array = try? jsonArray(text), let kind = array.first as? String else { return }
        switch kind {
        case "AUTH":
            if let challenge = array.dropFirst().first as? String {
                await authenticate(challenge: challenge)
            }
        case "EVENT":
            if array.count >= 3,
               let subID = array[1] as? String,
               let eventObj = array[2] as? [String: Any],
               let eventJSON = jsonString(eventObj) {
                continuation.yield(.event(subscriptionID: subID, eventJSON: eventJSON))
            }
        case "EOSE":
            if let subID = array.dropFirst().first as? String {
                continuation.yield(.eose(subscriptionID: subID))
            }
        case "CLOSED":
            if let subID = array.dropFirst().first as? String {
                let reason = array.count >= 3 ? (array[2] as? String ?? "") : ""
                subscriptions.removeValue(forKey: subID)
                continuation.yield(.closed(subscriptionID: subID, reason: reason))
            }
        case "OK", "NOTICE", "COUNT":
            break
        default:
            break
        }
    }

    private func authenticate(challenge: String) async {
        guard let event = try? signer.authEvent(challenge: challenge, relayURL: url.absoluteString),
              let eventObj = try? jsonObject(event) else { return }
        await sendFrame(["AUTH", eventObj])
        state = .authenticated
        // Re-send subscriptions now that we're authorized (p-gated reads).
        await resendSubscriptions()
    }

    // MARK: - Outbound framing

    private func sendReq(id: String, filtersJSON: String) async {
        guard let filters = try? jsonArray(filtersJSON) else { return }
        var frame: [Any] = ["REQ", id]
        frame.append(contentsOf: filters)
        await sendFrame(frame)
    }

    private func sendFrame(_ frame: [Any]) async {
        guard let transport else { return }
        guard JSONSerialization.isValidJSONObject(frame),
              let data = try? JSONSerialization.data(withJSONObject: frame),
              let text = String(data: data, encoding: .utf8) else { return }
        try? await transport.send(text)
    }

    // MARK: - JSON helpers

    private func jsonArray(_ s: String) throws -> [Any]? {
        try JSONSerialization.jsonObject(with: Data(s.utf8)) as? [Any]
    }

    private func jsonObject(_ s: String) throws -> [String: Any]? {
        try JSONSerialization.jsonObject(with: Data(s.utf8)) as? [String: Any]
    }

    private func jsonString(_ obj: [String: Any]) -> String? {
        guard let data = try? JSONSerialization.data(withJSONObject: obj) else { return nil }
        return String(data: data, encoding: .utf8)
    }
}
