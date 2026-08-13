# Buzz iOS (native SwiftUI) — Variant C

A native SwiftUI iOS client that reuses Buzz's **Rust** protocol/crypto core
instead of reimplementing it. This is the "shared Rust core + native UI" path:
the Rust core signs and verifies bytes; Swift owns the UI and the socket.

```
crates/buzz-core  ─┐
crates/buzz-sdk   ─┤─►  crates/buzz-ffi  ──(UniFFI)──►  BuzzCoreFFI.xcframework
                   │        (I/O-free wrapper)                    │
                   │                                              ▼
                   │                                   ios/  SwiftPM: BuzzCore
                   │                                     ├─ Buzz.swift      (idiomatic facade)
                   │                                     ├─ RelayClient.swift (URLSessionWebSocketTask, NIP-42)
                   │                                     └─ Generated/buzz_ffi.swift (UniFFI)
                   │                                              │
                   └──────────────────────────────────────►  ios/App (SwiftUI)
```

## Why this shape

- **`buzz-core` + `buzz-sdk` are I/O-free** (no tokio/sqlx) — ideal for FFI.
  They already provide event build/sign, signature+id verification, the 151
  canonical event kinds, filters, NIP-44/ECDH/HKDF (via `nostr` 0.44), NIP-AB
  pairing and NIP-OA auth tags.
- **The websocket stays in Swift** (`URLSessionWebSocketTask`) rather than
  dragging tokio + a TLS stack into the app binary. `buzz-ffi` only produces
  and verifies signed bytes; `RelayClient` owns connect/auth/subscribe.

## Build

Prereqs: Rust via hermit (`. ./bin/activate-hermit`), Xcode, and (for the app
project) `brew install xcodegen`.

```bash
# 1. Build the Rust core into an xcframework + Swift bindings
./scripts/ios-build-core.sh            # or --release

# 2a. Verify the core from Swift (builds + runs on a simulator)
cd ios && xcodebuild test -scheme BuzzCore \
  -destination 'platform=iOS Simulator,name=iPhone 16'

# 2b. Generate and open the app project
cd ios/App && xcodegen generate && open BuzzApp.xcodeproj
```

`scripts/ios-build-core.sh` cross-compiles `buzz-ffi` for device + simulator,
runs `uniffi-bindgen` to emit `Sources/BuzzCore/Generated/buzz_ffi.swift`, and
packages `Frameworks/BuzzCoreFFI.xcframework`. Both outputs are gitignored —
run the script after any change to `crates/buzz-ffi`.

## What works today

- `BuzzIdentity` — generate / restore keypairs (hex + `nsec`/`npub`), stored in
  the Keychain (`ios/App/Sources/Keychain.swift`).
- `BuzzSigner` — sign channel messages (kind 9) and NIP-42 auth events.
- `BuzzCrypto` — verify events, NIP-44 v2 encrypt/decrypt.
- `RelayClient` — connect, answer NIP-42 `AUTH`, `REQ`/`CLOSE`, publish, and
  dispatch incoming `EVENT`s.
- The SwiftUI app demonstrates generate → sign → verify end-to-end.

All four exercised through the Rust core, verified by `BuzzCoreTests` on a
simulator.

## Porting roadmap (from the Flutter app)

The Rust core covers protocol/crypto. The remaining work is UI + orchestration,
ported feature-by-feature while the Flutter app stays shipping:

1. ~~**Subscription manager**~~ ✅ `RelayClient` — reconnect/backoff,
   multiplexed REQ routing, per-sub EOSE, re-subscribe after reconnect+auth,
   `AsyncStream` of events. (`relay_session.dart` equivalent; rate-limit +
   closed-policy handling still to add.)
2. **More builders** — expose the rest of `buzz-sdk`'s ~70 builders through
   `buzz-ffi` (reactions, DMs, forum, profiles, channels). Channel messages +
   threaded replies are done (`sign_channel_message`, `sign_channel_reply`).
3. **Feature models** — reimplement the Riverpod providers (channels, read
   state, activity) as `@Observable` models fed by `RelayClient`.
4. **Views** — channel list, message timeline, compose, threads.
5. **Native media** — the existing Swift in `mobile/ios/` (attachment popover,
   media sanitizer, photo picker) can be reused directly.

### Threads — Slack-style

Threads follow Slack's model, not an inline reply tree:

- Replies are kept **out** of the channel timeline; the root message shows a
  "N replies" affordance with participant avatars and the last-reply time.
- Tapping the root opens the thread as a **separate panel/screen**; replies are
  composed there.

The data foundation is in place and unit-tested (`Message.swift`):
`Message` decodes NIP-10 markers into a `threadRootID`; `ChannelTimeline`
splits `topLevel` messages from per-root `replies(forRoot:)` and produces a
`ThreadSummary` (count, distinct participants, last-reply time). Replies are
signed via `BuzzSigner.reply(...)` (flat thread: root == parent). What remains
is the SwiftUI thread panel + the "N replies" row in the timeline.
```
