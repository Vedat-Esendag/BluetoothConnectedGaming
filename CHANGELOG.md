# Changelog

All notable changes to this project are documented here. Format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/); this project uses
[Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

### Added
- Pool keeps the match score across rematches, in the bar and on an end card with
  the 8-ball. The breaker sees the line to stay behind, and the phone taps when
  it becomes your turn.
- Finer Pool controls (ADR-0016): dragging the table turns the cue, more finely
  the slower the finger goes, tapping points it, and a separate bar sets the
  power. The cue starts each turn on a ball the player may hit.
- Pool pockets with real openings and jaws: balls can rattle and stay out, and
  one rolling along the rail passes the side pocket.
- Each Pool player sees the other aim, draw back, shoot and carry the cue ball.
- The breaker may place the cue ball behind the head string, two phones toss for
  the first break, and games won are counted across rematches.
- Sounds for the cue, ball hits, cushions and pockets, as loud as each contact
  was hard, with a tap from the phone for the stronger ones (ADR-0015).
- Holding Pool's tip control shows a large cue ball above the finger, with finer
  control than the small one.
- A cue that speeds up into the ball, follows through and fades.
- A richer Pool table: rounded corners, metal round the pockets, a foot spot,
  shadows under the cushions and a dark oak floor.
- Potted balls leave an empty place in a player's row, so the rest stay put.
- Pool looks real (ADR-0014): a rendered table with cloth, walnut rails and deep
  pockets, polished balls whose numbers and stripes roll as they move, balls
  that drop into the pockets, and a cue with its own shadow.
- Pool shows both players' remaining balls, the power of the shot being lined
  up, a hint for the first shot, a ring round a cue ball that may be moved, and
  a Leave button that asks before ending a live match.
- The balls travel evenly on the guest's phone, however unevenly the radio
  delivers them.
- Realistic Pool physics (ADR-0013): balls and table to the scale of a 7-foot
  bar table, balls that skid before they roll, follow, draw and side spin,
  cushions with their own bounce, and a break that opens the rack.
- Pool shot controls: an aim line with a ghost ball, a cue that draws back with
  power, a choice of where to strike the cue ball, and a dead zone so a stray
  touch never shoots and pushing the cue home cancels.
- Ball in hand: after a foul the next player drags the cue ball to any clear
  spot, on either phone.
- Both Pool players now see their group, the balls they have left, what the last
  foul was and why a game was lost. Either may start a rematch, and the break
  alternates.
- The Pool table stands upright on a portrait screen.
- **Two-device multiplayer works end to end.** A lobby (#6) hosts or joins, a
  handshake (#13) exchanges names and confirms roles, and the resulting
  `GameSession` is handed to the game (#17) — the argument that had been
  ignored since it was added.
- Concrete `PeerTransport` (#16) over a byte-level `PeerConnection` (#10), with
  length-prefixed chunking and bounded reassembly (ADR-0010) so frames larger
  than a BLE MTU survive the trip.
- Replay protection (#29): per-peer sequence tracking and identity pinning,
  enforced in the transport rather than documented and unimplemented.
- BLE host role (#7): the host advertises, runs a GATT server, accepts writes
  and pushes notifications — and serves exactly one joiner. Raw bidirectional
  byte exchange (#9) is the same `PeerConnection` on both sides.
- `LoopbackPeerConnection` (#11) in `test/support/`: two peers in-process at a
  20-byte chunk size, so the whole stack above the radio is testable in CI.
- Pool multiplayer (#14, #20, #21, #23): the host simulates and broadcasts at
  up to 30 Hz, the client renders and sends shots, turn state gates both devices'
  controls, and the winner card names the players.
- Real 8-ball rules (#22): group assignment on the first legal pot,
  first-contact and rail fouls observed by a forge2d contact listener, and a
  win condition that requires clearing your group before the 8. Calling shots is
  left out on purpose (ADR-0013).
- Coin Flip (#27), the second mini-game — proof that adding one touches nothing
  but its own folder and one line of `main.dart`.
- A committed design-token set (colour, spacing, radius, type, motion) and a
  `ThemeData` built from it, replacing Material defaults throughout.
- Connection-lost overlay (#28) and a Bluetooth-off banner (#36) driven by the
  live adapter state.
- `MiniGameRegistry` tests and a `@visibleForTesting` reset seam (#24).
- CI coverage floor of 80% (#25) via `tool/check_coverage.dart`, and the
  real-device smoke-test runbook (#26) that covers what CI cannot.
- Each phone notices within about 10 seconds that the other is gone, and at once
  when it leaves on purpose (ADR-0012).
- The screen stays on while hosting, joining and playing.
- The app can use Bluetooth on a Mac, so one can be the second player in a test.
- Players who picked different games are told so instead of being connected.
- Tests that run both radio adapters against the plugin's own iOS and Android
  classes, and a full host-and-join between two simulated iPhones.

### Changed
- **New look throughout** (ADR-0014): the shell follows the iPhone's own style,
  replacing the dark "felt and brass" theme. Each game now supplies a tagline
  and artwork through its `MiniGameDescriptor`.
- iPhones are held to portrait, and swiping from the left edge no longer leaves
  Pool while aiming.
- **Bluetooth backend swapped** from `flutter_blue_plus` to
  `bluetooth_low_energy` (ADR-0009). The old package implements the central
  role only — it cannot advertise or run a GATT server — so the entire
  multiplayer backlog was blocked behind a dependency that structurally could
  not host a game.
- `PeerTransport` is now a message channel only; discovery moved to the lobby
  (ADR-0011). Callers can no longer set `seq` or `senderId` — the transport
  owns both.
- `BleScanner.connect` returns a live `PeerConnection` instead of a provisional
  handle.

### Removed
- `JoinController` and `JoinScreen`, superseded by `LobbyController` and the
  lobby screen, which cover the same scan → connect flow and add hosting. Their
  test coverage was carried over and extended.

### Fixed
- The Coin Flip guest could only call the first flip: their buttons never came
  back for a second round.
- Pool rules: potting the 8-ball on any foul loses, potting it on the break
  spots it instead of ending the game, groups are no longer decided by the
  break, a cushion hit before the first ball no longer makes a shot legal, and
  the rack has the 8 in the middle.
- A scratched cue ball could reappear on top of another ball.
- The Pool guest could try to shoot while balls were still rolling, and could
  miss the frame that ended a shot.
- **No two phones could start a match.** The joiner looked the host up by an id
  no platform accepts, the host withdrew its Bluetooth service just before the
  handshake, and both sides read events that iOS does not have.
- Bytes that arrive before the match is set up are held instead of lost.
- Connecting, the handshake and disconnecting have time limits, so a host that
  vanished no longer hangs the lobby.
- A failed Bluetooth write ends the match instead of leaving both phones waiting.
- A slow link skips to the newest game state instead of working through old ones.
- A joiner that fails the handshake no longer ends hosting, and leaving the lobby
  mid-connect closes the link.
- On Android, larger packets are requested, and the first tap after granting
  permission works.
- CI pins Flutter 3.47.9 and Java 17, and checks pull requests on any branch.
- Hardening from a security review of the transport: outbound writes are
  serialized (concurrent sends interleaved their chunks and killed the
  session); dropped frames are counted rather than logged (the log queue was a
  remote memory-exhaustion vector); reassembly is no longer quadratic in a
  peer-chosen length; joiner writes are delivered in arrival order; advertised
  host names are scrubbed before they reach the host list.
- A client read turn state from its own rules engine, which never advances, so
  its controls never unlocked.
- The lobby closed the connection it had just handed to the game: handing off
  with `pushReplacement` disposed the lobby's controller, which disposed the
  `BleHost`, which closes the GATT link it is serving. Every hosted match would
  have died the instant it started, invisibly to a test suite where the host is
  a mock. The game is now pushed over the lobby, which stays mounted for the
  match.
- The rules engine scored pocketed balls before judging the shot, so potting
  the last ball of your group was judged as if you were already on the 8-ball.
- Removed `flutter_01.log`, committed by accident, and gitignored `*.log`.

### Previously in Unreleased

#### Added
- BLE GATT profile (#8, ADR-0006): a shared `GattContract` (service +
  state/input characteristic UUIDs) that the host (#7) and joiner (#8) agree on,
  with the host advertising the service UUID so the joiner can discover it.
- BLE joiner core (#8): a `BleScanner` interface and a `JoinController` state
  machine (scan → connect → discover) with a sealed `JoinState` and a
  `JoinFailureReason` taxonomy, fully unit-tested with `mocktail` (no hardware).
- BLE joiner adapter (#8): `FlutterBluePlusScanner`, the hardware-backed
  `BleScanner` that scans by service UUID, connects, and verifies the contract's
  characteristics. Isolated behind the interface; validated on-device (#26),
  not in CI.
- Join screen (#8): a minimal `JoinScreen` (scan → host list → connect) reached
  from the home shell via "Join a Bluetooth game", rendering a specific message
  and recovery action for every outcome (success and each failure), with
  screen-reader labels and icon+text (never colour-only) status.
- BLE testing & debugging strategy (#37): `docs/testing-ble.md` capturing the
  recommended dev loop, the tools to install, and the split between automated
  tests (no hardware) and manual two-device verification — plus ADR-0007
  recording a fake/loopback `PeerTransport` (in `test/`) as the no-hardware test
  seam (implementation tracked by #11).
- Peer message protocol (#12): a `MessageType` vocabulary
  (`handshake`/`input`/`state`/`ping`) as the canonical source for wire types,
  a wire protocol version field validated in `PeerMessage.fromWire`, and
  round-trip tests for every type. The issue's "move" is realized as `input`
  (see ADR-0005).
- Project scaffold: mini-game registry, `PeerTransport` abstraction, validated
  `PeerMessage`, Pool descriptor stub.
- Engineering setup: CLAUDE.md, review subagents, hooks, CI, ADRs.
- `CONTRIBUTING.md`: branch/PR flow, Conventional Commits, review gates,
  `/new-minigame`, and the definition of done.
- Pool simulation core (#19, ADR-0008): `forge2d` as a direct dependency and a
  headless, role-agnostic `PoolSimulation` (cue + 15 balls, rails, pockets) that
  steps deterministically with no Flame import, plus plain-Dart `ShotCommand`
  and `PoolSnapshot` value types. Covered by a determinism test (same inputs →
  identical snapshots, per ADR-0003) and rack/strike/rest tests.
- Pool rules (#22): a pure-Dart `PoolRulesEngine` for minimal 8-ball
  pass-and-play (pocket to keep shooting, scratch/miss passes the turn, 8-ball
  early = loss, 8-ball after clearing the rest = win), plus a `respawnCue` on
  the simulation so play continues after a scratch. Solids/stripes and complex
  fouls deferred to v2.
- Playable Pool (#20, #21, #23): a Flame `PoolGame` that drives the simulation
  at a fixed timestep and renders the snapshot, slingshot drag input
  (`shotFromDrag`), and a `PoolHud` turn indicator + winner/rematch card. The
  Pool tile now opens the local game instead of a "coming soon" stub.

### Changed
- Adopt `package:` imports and clear all `very_good_analysis` findings.
- Align naming: package stays `bluetooth_connected_gaming`; the product display
  name is **NearPlay** (resolved in #18), and README badges point at the repo.
- Scope Git LFS to `assets/`; keep platform launcher icons in normal git so the
  iOS/Android CI builds can read them.

### Removed
- Unused `equatable` dependency.
- `flutter_nearby_connections` dependency — deferred until the transport is
  implemented; it does not build under AGP 8.11 / Kotlin 2.2 yet (see ADR-0004).

### Fixed
- The `PeerTransport` doc comment named `flutter_nearby_connections` as the v1
  backend; corrected to raw BLE via `flutter_blue_plus`, which ADR-0002 records as
  the v1 transport (`flutter_nearby_connections` was deferred and removed in
  ADR-0004).
