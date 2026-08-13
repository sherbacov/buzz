import Foundation
import Observation
import BuzzCore

/// Drives a single channel: holds the message set, derives a ``ChannelTimeline``
/// (top-level vs. per-thread), and composes new messages/replies through the
/// Rust core (`BuzzSigner`).
///
/// Works in two modes:
/// - **seed** (offline demo): no `publish` sink; posts stay local.
/// - **live**: `publish` sends the signed event to the relay, and
///   `ingest(_:)` is fed by `RelayClient.events`.
@MainActor
@Observable
final class ChannelViewModel {
    let channelID: String
    let channelName: String
    let myPubkey: String

    let imageStore: AuthedImageStore?

    private let signer: BuzzSigner
    private let directory: [String: Person]
    private let profiles: ProfileStore?
    private let agents: AgentRegistry?
    private let publish: (@Sendable (String) async -> Void)?
    /// Called when the channel is opened (drives read-state).
    var onOpen: (() -> Void)?
    /// Mark the channel unread (live mode); nil in the offline demo.
    var onMarkUnread: (() -> Void)?
    private var raw: [Message]

    /// pubkey → time their typing indicator expires.
    private var typing: [String: Date] = [:]
    private var lastTypingSent = Date.distantPast
    private var pruneTimer: Timer?

    private(set) var timeline: ChannelTimeline
    /// messageID → emoji → set of reactor pubkeys.
    private(set) var reactions: [String: [String: Set<String>]] = [:]
    /// Channel member pubkeys (kind:39002) — mentionable even without posting.
    private(set) var members: Set<String> = []

    init(
        identity: BuzzIdentity,
        channelID: String,
        channelName: String,
        seed: [Message] = [],
        directory: [String: Person] = Seed.directory,
        profiles: ProfileStore? = nil,
        agents: AgentRegistry? = nil,
        imageStore: AuthedImageStore? = nil,
        publish: (@Sendable (String) async -> Void)? = nil
    ) {
        self.channelID = channelID
        self.channelName = channelName
        self.myPubkey = identity.publicHex
        self.signer = BuzzSigner(secret: identity.secretHex)
        self.directory = directory
        self.profiles = profiles
        self.agents = agents
        self.imageStore = imageStore
        self.publish = publish
        self.raw = seed
        self.timeline = ChannelTimeline(seed)
    }

    /// Convenience for the seeded demo workspace.
    convenience init(identity: BuzzIdentity, channel: Channel) {
        self.init(
            identity: identity,
            channelID: channel.id,
            channelName: channel.name,
            seed: channel.seed
        )
    }

    // MARK: - Display

    func displayName(_ pubkey: String) -> String {
        if let name = profiles?.name(for: pubkey) { return name }
        if pubkey == myPubkey { return "You" }
        return directory[pubkey]?.name ?? String(pubkey.prefix(8))
    }

    func emoji(_ pubkey: String) -> String {
        if pubkey == myPubkey { return "🫵" }
        return directory[pubkey]?.emoji ?? "👤"
    }

    /// Everything the avatar needs: picture (kind:0) → seed emoji → initial.
    func avatarInfo(_ pubkey: String) -> AvatarInfo {
        let emoji = pubkey == myPubkey ? "🫵" : directory[pubkey]?.emoji
        return AvatarInfo(
            name: displayName(pubkey),
            emoji: emoji,
            pictureURL: profiles?.pictureURL(for: pubkey),
            pubkey: pubkey
        )
    }

    // MARK: - Compose (real signing via the Rust core)

    func post(_ content: String, mentions: [String] = []) {
        let text = content.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty,
              let json = try? signer.channelMessage(channelID: channelID, content: text, mentions: mentions),
              let message = Message(eventJSON: json) else { return }
        send(message, json)
    }

    // MARK: - Mention autocomplete

    struct MentionCandidate: Identifiable, Equatable {
        let id: String      // pubkey
        let name: String
        let avatar: AvatarInfo
        let isAgent: Bool
    }

    /// Candidates (users + agents) matching a partial `@query`. Users come from
    /// known profiles + the seed directory; agents come from the kind:10100
    /// registry and are included even if they've never posted.
    func mentionCandidates(_ query: String) -> [MentionCandidate] {
        var names: [String: String] = [:]
        // Channel members (incl. agents) — mentionable even without posting.
        for pubkey in members {
            names[pubkey] = profiles?.name(for: pubkey) ?? directory[pubkey]?.name ?? String(pubkey.prefix(8))
        }
        if let profiles {
            for (pubkey, profile) in profiles.profiles {
                if let name = profile.name { names[pubkey] = name }
            }
        }
        for (pubkey, person) in directory { names[pubkey] = person.name }
        // Ensure every known agent is mentionable, named or not.
        if let agents {
            for pubkey in agents.agents where names[pubkey] == nil {
                names[pubkey] = profiles?.name(for: pubkey) ?? String(pubkey.prefix(8))
            }
        }
        names.removeValue(forKey: myPubkey)

        let q = query.lowercased()
        return names
            .filter { q.isEmpty || $0.value.lowercased().contains(q) }
            .sorted { lhs, rhs in
                // Agents first, then alphabetical.
                let la = agents?.isAgent(lhs.key) ?? false
                let ra = agents?.isAgent(rhs.key) ?? false
                if la != ra { return la }
                return lhs.value.lowercased() < rhs.value.lowercased()
            }
            .prefix(6)
            .map {
                MentionCandidate(
                    id: $0.key,
                    name: $0.value,
                    avatar: avatarInfo($0.key),
                    isAgent: agents?.isAgent($0.key) ?? false
                )
            }
    }

    func reply(toRoot rootID: String, _ content: String) {
        let text = content.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty,
              let json = try? signer.reply(channelID: channelID, content: text, rootID: rootID),
              let message = Message(eventJSON: json) else { return }
        send(message, json)
    }

    /// Optimistically show the message, then publish it to the relay (live mode).
    private func send(_ message: Message, _ json: String) {
        ingest(message)
        if let publish {
            Task { await publish(json) }
        }
    }

    /// Merge one message into the timeline (dedup handled by ``ChannelTimeline``).
    func ingest(_ message: Message) {
        raw.append(message)
        timeline = ChannelTimeline(raw)
    }

    /// Record channel members (kind:39002) for @mention suggestions.
    func addMembers(_ pubkeys: [String]) {
        members.formUnion(pubkeys)
    }

    // MARK: - Reactions

    /// React to a message; signs (Rust core), shows optimistically, publishes.
    func react(to messageID: String, emoji: String) {
        guard let json = try? signer.reaction(to: messageID, emoji: emoji),
              let reaction = Reaction(eventJSON: json) else { return }
        ingestReaction(reaction)
        if let publish {
            Task { await publish(json) }
        }
    }

    func ingestReaction(_ reaction: Reaction) {
        reactions[reaction.targetID, default: [:]][reaction.emoji, default: []].insert(reaction.pubkey)
    }

    /// Aggregated pills for a message: emoji, count, and whether I reacted.
    /// Ordered by count desc, then emoji.
    func reactionPills(for messageID: String) -> [(emoji: String, count: Int, mine: Bool)] {
        guard let byEmoji = reactions[messageID] else { return [] }
        return byEmoji
            .map { (emoji: $0.key, count: $0.value.count, mine: $0.value.contains(myPubkey)) }
            .sorted { ($0.count, $1.emoji) > ($1.count, $0.emoji) }
    }

    // MARK: - Typing

    /// Publish a typing indicator, throttled to at most once every 3s.
    func notifyTyping() {
        guard let publish else { return }
        let now = Date()
        guard now.timeIntervalSince(lastTypingSent) > 3 else { return }
        lastTypingSent = now
        guard let json = try? signer.typing(channelID: channelID) else { return }
        Task { await publish(json) }
    }

    /// Record that `pubkey` is typing (expires in 8s).
    func ingestTyping(_ pubkey: String) {
        guard pubkey != myPubkey else { return }
        typing[pubkey] = Date().addingTimeInterval(8)
        ensurePruneTimer()
    }

    /// Display names of people currently typing (excluding me, excluding stale).
    func typingNames() -> [String] {
        let now = Date()
        return typing
            .filter { $0.value > now }
            .keys
            .map { displayName($0) }
            .sorted()
    }

    private func ensurePruneTimer() {
        guard pruneTimer == nil else { return }
        pruneTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.pruneTyping() }
        }
    }

    private func pruneTyping() {
        let now = Date()
        typing = typing.filter { $0.value > now }
        if typing.isEmpty {
            pruneTimer?.invalidate()
            pruneTimer = nil
        }
    }
}
