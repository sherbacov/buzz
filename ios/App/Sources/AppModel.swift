import Foundation
import Observation
import BuzzCore

/// App-wide state. Holds the current identity and exercises the Rust core so
/// the scaffold demonstrates a real end-to-end path (generate → sign → verify).
///
/// This is where the port grows: channel list, message timeline, and read
/// state — currently in the Flutter Riverpod providers — become `@Observable`
/// models here, all fed by ``RelayClient`` + ``BuzzSigner``.
@MainActor
@Observable
final class AppModel {
    var identity: BuzzIdentity?
    var lastSignedEvent: String?
    var verifyResult: String?
    var errorMessage: String?

    init() {
        if let secret = Keychain.loadSecret() {
            identity = try? BuzzIdentity.fromSecret(secret)
        }
    }

    func generateIdentity() {
        do {
            let id = try BuzzIdentity.generate()
            Keychain.saveSecret(id.secretHex)
            identity = id
            errorMessage = nil
        } catch {
            errorMessage = "generate failed: \(error)"
        }
    }

    func forgetIdentity() {
        Keychain.deleteSecret()
        identity = nil
        lastSignedEvent = nil
        verifyResult = nil
    }

    /// Demo: sign a channel message with the Rust core, then verify it back.
    func signDemoMessage(content: String) {
        guard let identity else { return }
        do {
            let signer = BuzzSigner(secret: identity.secretHex)
            let json = try signer.channelMessage(
                channelID: "3f2504e0-4f89-41d3-9a0c-0305e82c3301",
                content: content
            )
            lastSignedEvent = prettyJSON(json)
            try BuzzCrypto.verify(eventJSON: json)
            verifyResult = "✓ signature + id verified by Rust core"
            errorMessage = nil
        } catch {
            errorMessage = "sign/verify failed: \(error)"
        }
    }

    private func prettyJSON(_ s: String) -> String {
        guard let data = s.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data),
              let pretty = try? JSONSerialization.data(withJSONObject: obj, options: [.prettyPrinted, .sortedKeys]),
              let out = String(data: pretty, encoding: .utf8) else { return s }
        return out
    }
}
