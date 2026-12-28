# 0012. Stay on BLE for iPhone play, and own liveness

Date: 2026-12-28

## Status
Accepted. Amends ADR-0005 (message types), ADR-0009 (single occupancy) and
ADR-0011 (handshake contents).

## Context
NearPlay is being aimed at iPhone first, possibly iPhone only. That reopens
ADR-0002: with one platform, Apple's own nearby links become possible.

At the same time the BLE stack could not start a match on any two phones, and
nothing noticed a peer that was killed or walked away.

| | BLE (today) | Network framework, peer-to-peer | MultipeerConnectivity |
|---|---|---|---|
| Status | Supported | Supported, Apple's recommendation | Deprecated; TN3213 points to Network framework |
| Needs | Bluetooth permission | Wi-Fi radio on, Local Network permission | Same as Network framework |
| Reaches | iPhone and Android | Apple only | Apple only |
| Speed | Tens of KB/s, enough for Pool's ~6 KB/s | Far more than any game here needs | Same |
| Cost | Fix what exists | Write and maintain a Swift plugin | Same, on a dead end |

Developers also report peer-to-peer Network framework connections failing on
iOS 26 with no router nearby, which is where NearPlay is meant to be used.

## Decision
**Stay on BLE.** The games planned are turn-based or send a few inputs, so they
do not need more bandwidth, and Android keeps working at no cost.

`PeerConnection` stays the seam. Another link can be added behind it without
touching a game. Revisit, starting with a Network framework plugin, if the
two-iPhone smoke test shows visible lag or unreliable connecting, or if a game
needs continuous real-time play such as air hockey.

**The GATT service stays published for the whole match.** ADR-0009 withdrew it
once a joiner was accepted, but the match runs over it. Single occupancy is
enforced by refusing newcomers' subscriptions and writes, and by disconnecting
them where the platform can (Android; iOS has no such call).

**The transport owns liveness.** iOS tells a host nothing when a joiner's app
is killed.
- Each side sends `ping` every 2 seconds. Four silent beats in a row and the
  peer is gone on the next one, so about 10 seconds.
- `bye`, a new message type, ends the match at once when a player leaves.
- A failed write ends the session, since the peer may hold half a frame.
- `ping` and `bye` pass the same gates as any frame and never reach a game.

**Waiting is bounded.** CoreBluetooth never gives up on a connect. Each connect
step has 10 seconds, the handshake 10, going on air 5, a disconnect 2.

**A newer `state` frame replaces one still queued.** Snapshots are whole, so a
slow link delivers fewer of them instead of old ones. It never overtakes
another message type.

**The handshake carries the game id.** Scans find hosts of every game. A
mismatch is explained to the joiner, and the host goes on hosting. The same
goes for any joiner that fails the handshake, so a stranger cannot end hosting.

**New dependency: `wakelock_plus`.** Auto-lock suspends the app and with it the
match, so the screen stays on while hosting, joining and playing.

## Consequences
- Locking a phone or leaving the app for more than about 10 seconds ends the
  match for good. Resuming needs a session identity (ADR-0010 addendum).
- An older build without `bye` or the game id cannot play a newer one. No build
  has been released, so the wire version is unchanged.
- Anyone nearby can still take the second seat by joining first. The host sees
  who joined, but is not asked. Asking is a lobby feature, not done here.
- The radio adapters now run in CI against the plugin's own iOS and Android
  classes and a fake radio pair, so they count towards coverage. That does not
  replace the smoke test: **no part of this has run on a real radio yet.**
