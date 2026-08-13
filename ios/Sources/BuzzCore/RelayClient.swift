import Foundation

/// A minimal, native NIP-01 / NIP-42 relay client built on
/// `URLSessionWebSocketTask`.
///
/// This is the "socket lifecycle lives in Swift" half of the architecture: the
/// Rust core signs and verifies bytes, Swift owns the connection. It is a
/// deliberately small skeleton — connect, authenticate, subscribe, publish —
/// meant to grow into the full subscription manager (reconnect/backoff, EOSE
/// routing, rate-limit handling) that the Flutter `relay_session.dart`
/// currently provides.
public actor RelayClient {
    public enum State: Sendable, Equatable {
        case disconnected
        case connecting
        case connected
        case authenticated
    }

    public enum RelayError: Error {
        case notConnected
        case encoding
        case socket(String)
    }

    /// Called with each event's JSON as it arrives on any live subscription.
    public typealias EventHandler = @Sendable (_ subscriptionID: String, _ eventJSON: String) -> Void

    private let relayURL: URL
    private let signer: BuzzSigner
    private let session: URLSession
    private var task: URLSessionWebSocketTask?
    private(set) var state: State = .disconnected
    private var onEvent: EventHandler?

    public init(relayURL: URL, signer: BuzzSigner, session: URLSession = .shared) {
        self.relayURL = relayURL
        self.signer = signer
        self.session = session
    }

    public func setEventHandler(_ handler: @escaping EventHandler) {
        self.onEvent = handler
    }

    /// Open the websocket and start the receive loop. Returns once the socket
    /// is open; NIP-42 authentication happens lazily when the relay issues an
    /// `AUTH` challenge.
    public func connect() throws {
        guard state == .disconnected else { return }
        state = .connecting
        let task = session.webSocketTask(with: relayURL)
        self.task = task
        task.resume()
        state = .connected
        Task { await self.receiveLoop() }
    }

    /// Send a `REQ` opening a subscription. `filtersJSON` is a JSON array of
    /// NIP-01 filter objects, e.g. `[{"kinds":[9],"#h":["<uuid>"]}]`.
    public func subscribe(id: String, filtersJSON: String) throws {
        guard let filters = try jsonArray(filtersJSON) else { throw RelayError.encoding }
        var frame: [Any] = ["REQ", id]
        frame.append(contentsOf: filters)
        try send(frame)
    }

    /// Close a subscription.
    public func close(id: String) throws {
        try send(["CLOSE", id])
    }

    /// Publish a signed event (JSON produced by ``BuzzSigner``).
    public func publish(eventJSON: String) throws {
        guard let event = try jsonObject(eventJSON) else { throw RelayError.encoding }
        try send(["EVENT", event])
    }

    public func disconnect() {
        task?.cancel(with: .goingAway, reason: nil)
        task = nil
        state = .disconnected
    }

    // MARK: - Receive loop

    private func receiveLoop() async {
        guard let task else { return }
        do {
            let message = try await task.receive()
            switch message {
            case .string(let text):
                await handle(text)
            case .data(let data):
                if let text = String(data: data, encoding: .utf8) { await handle(text) }
            @unknown default:
                break
            }
            await receiveLoop()
        } catch {
            state = .disconnected
        }
    }

    private func handle(_ text: String) async {
        guard let array = try? jsonArray(text), let kind = array.first as? String else {
            return
        }
        switch kind {
        case "AUTH":
            // ["AUTH", "<challenge>"]
            if let challenge = array.dropFirst().first as? String {
                await authenticate(challenge: challenge)
            }
        case "EVENT":
            // ["EVENT", "<subid>", {event}]
            if array.count >= 3,
               let subID = array[1] as? String,
               let eventObj = array[2] as? [String: Any],
               let eventJSON = jsonString(eventObj) {
                onEvent?(subID, eventJSON)
            }
        case "OK", "EOSE", "CLOSED", "NOTICE", "COUNT":
            break
        default:
            break
        }
    }

    private func authenticate(challenge: String) async {
        guard let event = try? signer.authEvent(challenge: challenge, relayURL: relayURL.absoluteString),
              let eventObj = try? jsonObject(event) else { return }
        do {
            try send(["AUTH", eventObj])
            state = .authenticated
        } catch {
            // stay connected; a failed AUTH send will surface on the next op
        }
    }

    // MARK: - Framing helpers

    private func send(_ frame: [Any]) throws {
        guard let task else { throw RelayError.notConnected }
        guard JSONSerialization.isValidJSONObject(frame),
              let data = try? JSONSerialization.data(withJSONObject: frame),
              let text = String(data: data, encoding: .utf8) else {
            throw RelayError.encoding
        }
        task.send(.string(text)) { _ in }
    }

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
