import XCTest
@testable import BuzzCore

final class MessageTests: XCTestCase {
    private let channel = "3f2504e0-4f89-41d3-9a0c-0305e82c3301"

    private func makeIdentity() throws -> (BuzzIdentity, BuzzSigner) {
        let id = try BuzzIdentity.generate()
        return (id, BuzzSigner(secret: id.secretHex))
    }

    func testParsesTopLevelMessage() throws {
        let (_, signer) = try makeIdentity()
        let json = try signer.channelMessage(channelID: channel, content: "top level")
        let msg = try XCTUnwrap(Message(eventJSON: json))
        XCTAssertEqual(msg.content, "top level")
        XCTAssertEqual(msg.channelID, channel)
        XCTAssertFalse(msg.isReply)
        XCTAssertNil(msg.threadRootID)
    }

    func testParsesFlatReplyPointingAtRoot() throws {
        let (_, signer) = try makeIdentity()
        let rootJSON = try signer.channelMessage(channelID: channel, content: "root")
        let root = try XCTUnwrap(Message(eventJSON: rootJSON))

        let replyJSON = try signer.reply(channelID: channel, content: "a reply", rootID: root.id)
        let reply = try XCTUnwrap(Message(eventJSON: replyJSON))
        XCTAssertTrue(reply.isReply)
        XCTAssertEqual(reply.threadRootID, root.id)
    }

    func testTimelineSeparatesTopLevelFromThreadReplies() throws {
        let (aliceID, alice) = try makeIdentity()
        let (bobID, bob) = try makeIdentity()

        let rootJSON = try alice.channelMessage(channelID: channel, content: "start a thread")
        let root = try XCTUnwrap(Message(eventJSON: rootJSON))
        let other = try XCTUnwrap(Message(eventJSON: alice.channelMessage(channelID: channel, content: "unrelated")))

        let r1 = try XCTUnwrap(Message(eventJSON: bob.reply(channelID: channel, content: "reply 1", rootID: root.id)))
        let r2 = try XCTUnwrap(Message(eventJSON: alice.reply(channelID: channel, content: "reply 2", rootID: root.id)))
        let r3 = try XCTUnwrap(Message(eventJSON: bob.reply(channelID: channel, content: "reply 3", rootID: root.id)))

        let timeline = ChannelTimeline([root, other, r1, r2, r3])

        // Slack: only non-replies show in the channel timeline.
        let topIDs = Set(timeline.topLevel.map(\.id))
        XCTAssertEqual(topIDs, Set([root.id, other.id]))

        // The thread holds all three replies.
        XCTAssertEqual(timeline.replies(forRoot: root.id).map(\.id), [r1.id, r2.id, r3.id])

        // Slack-style summary: count, distinct participants, last-reply time.
        let summary = try XCTUnwrap(timeline.summary(forRoot: root.id))
        XCTAssertEqual(summary.replyCount, 3)
        XCTAssertEqual(Set(summary.participantPubkeys), Set([bobID.publicHex, aliceID.publicHex]))
        XCTAssertEqual(summary.participantPubkeys.first, bobID.publicHex, "first replier leads the avatar cluster")
        XCTAssertEqual(summary.lastReplyAt, [r1, r2, r3].map(\.createdAt).max())
        XCTAssertNil(timeline.summary(forRoot: other.id), "no replies → no thread summary")
    }

    func testTimelineDedupesById() throws {
        let (_, signer) = try makeIdentity()
        let json = try signer.channelMessage(channelID: channel, content: "dup")
        let m = try XCTUnwrap(Message(eventJSON: json))
        let timeline = ChannelTimeline([m, m, m])
        XCTAssertEqual(timeline.messages.count, 1)
    }
}
