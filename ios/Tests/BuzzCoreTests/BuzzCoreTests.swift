import XCTest
@testable import BuzzCore

final class BuzzCoreTests: XCTestCase {
    func testIdentityRoundTrips() throws {
        let id = try BuzzIdentity.generate()
        let fromHex = try BuzzIdentity.fromSecret(id.secretHex)
        let fromNsec = try BuzzIdentity.fromSecret(id.nsec)
        XCTAssertEqual(fromHex.publicHex, id.publicHex)
        XCTAssertEqual(fromNsec.publicHex, id.publicHex)
        XCTAssertTrue(id.npub.hasPrefix("npub1"))
        XCTAssertTrue(id.nsec.hasPrefix("nsec1"))
    }

    func testSignedMessageVerifies() throws {
        let id = try BuzzIdentity.generate()
        let signer = BuzzSigner(secret: id.secretHex)
        let json = try signer.channelMessage(
            channelID: "3f2504e0-4f89-41d3-9a0c-0305e82c3301",
            content: "hello from swift"
        )
        XCTAssertNoThrow(try BuzzCrypto.verify(eventJSON: json))
    }

    func testTamperedMessageFailsVerification() throws {
        let id = try BuzzIdentity.generate()
        let signer = BuzzSigner(secret: id.secretHex)
        let json = try signer.channelMessage(
            channelID: "3f2504e0-4f89-41d3-9a0c-0305e82c3301",
            content: "original"
        )
        let tampered = json.replacingOccurrences(of: "original", with: "tampered!")
        XCTAssertThrowsError(try BuzzCrypto.verify(eventJSON: tampered))
    }

    func testNip44RoundTrips() throws {
        let alice = try BuzzIdentity.generate()
        let bob = try BuzzIdentity.generate()
        let ct = try BuzzCrypto.encrypt(secret: alice.secretHex, peerPubkey: bob.publicHex, plaintext: "secret")
        let pt = try BuzzCrypto.decrypt(secret: bob.secretHex, peerPubkey: alice.publicHex, ciphertext: ct)
        XCTAssertEqual(pt, "secret")
    }
}
