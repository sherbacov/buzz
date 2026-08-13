import Foundation

/// The raw text-frame transport under ``RelayClient``.
///
/// Abstracting the socket lets the subscription/reconnect logic be unit-tested
/// against an in-memory mock, with no relay required. The production
/// implementation is ``URLSessionWebSocketTransport``.
public protocol RelayTransport: Sendable {
    /// Open the connection. Returns once the socket is ready to send/receive.
    func connect() async throws
    /// Send one text frame.
    func send(_ text: String) async throws
    /// Await the next inbound text frame. Throws when the connection drops.
    func receive() async throws -> String
    /// Tear the connection down.
    func close()
}

/// `URLSessionWebSocketTask`-backed transport — the native socket that keeps
/// tokio out of the app binary.
public final class URLSessionWebSocketTransport: RelayTransport, @unchecked Sendable {
    private let url: URL
    private let session: URLSession
    private var task: URLSessionWebSocketTask?

    public init(url: URL, session: URLSession = .shared) {
        self.url = url
        self.session = session
    }

    public func connect() async throws {
        let task = session.webSocketTask(with: url)
        self.task = task
        task.resume()
    }

    public func send(_ text: String) async throws {
        guard let task else { throw RelayClient.RelayError.notConnected }
        try await task.send(.string(text))
    }

    public func receive() async throws -> String {
        guard let task else { throw RelayClient.RelayError.notConnected }
        switch try await task.receive() {
        case .string(let text):
            return text
        case .data(let data):
            return String(decoding: data, as: UTF8.self)
        @unknown default:
            return ""
        }
    }

    public func close() {
        task?.cancel(with: .goingAway, reason: nil)
        task = nil
    }
}

/// Exponential backoff with jitter-free, capped delays. Used by the reconnect
/// supervisor.
struct Backoff {
    private let base: Double
    private let factor: Double
    private let cap: Double
    private var attempt: Int = 0

    init(base: Double = 0.5, factor: Double = 2.0, cap: Double = 30.0) {
        self.base = base
        self.factor = factor
        self.cap = cap
    }

    mutating func reset() { attempt = 0 }

    /// Next delay in nanoseconds, then advances the attempt counter.
    mutating func nextNanos() -> UInt64 {
        let seconds = min(cap, base * pow(factor, Double(attempt)))
        attempt += 1
        return UInt64(seconds * 1_000_000_000)
    }
}
