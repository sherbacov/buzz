import XCTest
@testable import BuzzCore

/// Live invite-redemption test against a real relay. Skipped unless `BUZZ_LIVE`
/// is set (hits the network). Run with:
///
///     TEST_RUNNER_BUZZ_LIVE=1 xcodebuild test -scheme BuzzCore \
///       -only-testing:BuzzCoreTests/InviteLiveTests \
///       -destination 'platform=iOS Simulator,name=iPhone 16'
final class InviteLiveTests: XCTestCase {
    private let shareURL = "https://buzz.dgtlnet.com/invite/v2.DlIIG2we-4B-UEn6m2UhN-QE5ndYspit1LSUblg1e4c"

    func testClaimsInviteWithFreshKey() async throws {
        try XCTSkipUnless(
            ProcessInfo.processInfo.environment["BUZZ_LIVE"] != nil,
            "set BUZZ_LIVE=1 to run the live invite test"
        )
        let parsed = try XCTUnwrap(InviteClient.parse(shareURL: shareURL))
        let identity = try BuzzIdentity.generate()
        let client = InviteClient(httpsBase: parsed.httpsBase)

        let claim = try await client.claim(code: parsed.code, identity: identity)
        XCTAssertTrue(["joined", "already_member"].contains(claim.status), "status=\(claim.status)")
        XCTAssertFalse(claim.communityID.isEmpty)
        print("LIVE claim → status=\(claim.status) community=\(claim.communityID) host=\(claim.host) role=\(claim.role)")
    }
}
