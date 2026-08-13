import Foundation
import CryptoKit

/// Result of redeeming a Buzz invite.
public struct InviteClaim: Sendable, Equatable {
    public let status: String       // "joined" | "already_member"
    public let communityID: String
    public let host: String
    public let role: String
}

/// Redeems Buzz invites over HTTPS with a NIP-98 auth header.
///
/// Redeeming an invite is the one join-critical HTTP step (it writes community
/// membership server-side); everything else is Nostr-over-WebSocket via
/// ``RelayClient``. The relay recomputes the expected `u` URL from the Host
/// header, so `httpsBase` must match the relay host exactly.
public struct InviteClient: Sendable {
    public enum InviteError: Error, Equatable {
        case badURL
        case http(status: Int, body: String)
        case decode(String)
    }

    private let httpsBase: URL
    private let session: URLSession

    /// - Parameter httpsBase: e.g. `https://buzz.dgtlnet.com`.
    public init(httpsBase: URL, session: URLSession = .shared) {
        self.httpsBase = httpsBase
        self.session = session
    }

    /// Derive the invite host + relay base + code from a share URL like
    /// `https://buzz.dgtlnet.com/invite/v2.<token>`.
    public static func parse(shareURL: String) -> (httpsBase: URL, relayURL: URL, code: String)? {
        guard let url = URL(string: shareURL),
              let host = url.host,
              let code = url.pathComponents.last, code.hasPrefix("v2.") else { return nil }
        guard let https = URL(string: "https://\(host)"),
              let wss = URL(string: "wss://\(host)") else { return nil }
        return (https, wss, code)
    }

    /// Redeem `code` for `identity`. Idempotent — repeat claims return
    /// `already_member`.
    public func claim(code: String, identity: BuzzIdentity) async throws -> InviteClaim {
        guard let url = URL(string: httpsBase.absoluteString + "/api/invites/claim") else {
            throw InviteError.badURL
        }
        let body = try JSONSerialization.data(withJSONObject: ["code": code])
        let payloadHex = SHA256.hash(data: body).map { String(format: "%02x", $0) }.joined()
        let nonce = UUID().uuidString

        let authEvent = try signHttpAuth(
            secret: identity.secretHex,
            url: url.absoluteString,
            method: "POST",
            nonce: nonce,
            payloadSha256Hex: payloadHex
        )
        let authHeader = "Nostr " + Data(authEvent.utf8).base64EncodedString()

        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.httpBody = body
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue(authHeader, forHTTPHeaderField: "Authorization")

        let (data, response) = try await session.data(for: req)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else {
            throw InviteError.http(status: status, body: String(decoding: data, as: UTF8.self))
        }
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let claimStatus = obj["status"] as? String,
              let community = obj["community_id"] as? String else {
            throw InviteError.decode(String(decoding: data, as: UTF8.self))
        }
        return InviteClaim(
            status: claimStatus,
            communityID: community,
            host: obj["host"] as? String ?? httpsBase.host ?? "",
            role: obj["role"] as? String ?? "member"
        )
    }
}
