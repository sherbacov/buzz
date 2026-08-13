import Foundation
import CryptoKit

/// Builds NIP-98 `Authorization: Nostr <base64>` headers for authenticated HTTP
/// requests to the relay (invite claim, Blossom media download, …).
public enum NIP98 {
    /// Header value for `method` `url` with an optional request `body`.
    public static func authorization(
        secret: String,
        url: URL,
        method: String,
        body: Data = Data()
    ) throws -> String {
        let payloadHex = body.isEmpty
            ? ""
            : SHA256.hash(data: body).map { String(format: "%02x", $0) }.joined()
        let event = try signHttpAuth(
            secret: secret,
            url: url.absoluteString,
            method: method,
            nonce: UUID().uuidString,
            payloadSha256Hex: payloadHex
        )
        return "Nostr " + Data(event.utf8).base64EncodedString()
    }
}

/// Builds BUD-01 Blossom `Authorization` headers for relay media downloads.
public enum Blossom {
    /// Server-scoped `t=get` header authorizing reads of any blob on `host`.
    public static func getAuthorization(secret: String, host: String) throws -> String {
        let event = try signBlossomGet(secret: secret, serverHost: host)
        return "Nostr " + Data(event.utf8).base64EncodedString()
    }
}
