# Testing & debugging BLE in NearPlay

How to develop and test the Bluetooth transport without losing your mind to
two-phone setups. This is the strategy doc that issue
[#37](https://github.com/Vedat-Esendag/BluetoothConnectedGaming/issues/37) asked
for; the test-seam decision behind it is recorded in
[ADR-0007](adr/0007-fake-transport-test-seam.md).

## The one rule that saves the most time

**A loopback/fake transport proves your *codec and logic* are right. It does not
prove *BLE* works.** MTU negotiation, GATT fragmentation, advertising drops,
reconnection, and timing are invisible to an in-memory fake and only show up on
real radios. So: push everything you can onto the no-hardware path, and spend
scarce two-phone time only on what genuinely needs it.

## What's testable where

| Layer | Needs | How |
| --- | --- | --- |
| `PeerMessage.fromWire` validation (the security boundary) | **Zero hardware** | Unit tests feeding raw bytes (`test/core/peer_message_test.dart`) |
| Lobby flow (host, scan, connect) | **Zero hardware** | Mock `BleScanner` and `BleHost` with `mocktail` (`LobbyController`) |
| Radio adapters against the plugin's Dart code | **Zero hardware** | `test/core/transport/ble/` |
| Handshake, dispatch, game rules/scoring (`PeerTransport` consumers) | **Zero hardware** | `LoopbackPeerConnection` |
| Connection mechanics: advertise / discover / connect / MTU / notify / disconnect | **One phone + a generic BLE tool** | nRF Connect / LightBlue standing in for the second peer at the GATT level |
| Real end-to-end `PeerMessage` exchange, reconnect, timing | **Two phones** | Two `flutter run` sessions; smoke-test runbook (#26) |

---

## Automated tests (no hardware) — the bulk of coverage

### Hostile-input testing of the boundary

`PeerMessage.fromWire` is the security boundary (CLAUDE.md rule #2): every inbound
frame is parsed through it, and it throws `PeerMessageError` on anything
malformed, oversized (> 16 KB), wrong-version, or out-of-contract. **It needs no
transport** — you hand it raw `List<int>` bytes directly, which is exactly how a
hostile peer's frame would arrive.

This is already covered in
[`test/core/peer_message_test.dart`](../test/core/peer_message_test.dart):
non-JSON bytes, oversized frames, bad `senderId` (including path-traversal-shaped
values), negative `seq`, type-length limits, and version mismatches. Extend that
file when the contract grows; a property-based/fuzz pass over `fromWire` is a
cheap future addition since the function is pure.

### The stack over a loopback link

`LoopbackPeerConnection` (`test/support/`) joins two peers in one process,
cutting frames into 20-byte chunks as the slowest real link would. The handshake,
the transport's checks and two-device Pool all run over it. It can drop the link,
fail writes, and inject hostile bytes.

### The radio adapters over the plugin's own classes

`test/core/transport/ble/` runs both adapters without a phone:
- `ios_adapters_test.dart` and `android_adapters_test.dart` run them against the
  plugin's real platform classes, mocking only the native side. They catch calls
  the plugin refuses on one platform.
- `two_iphones_test.dart` runs a host and a joiner end to end over a fake radio
  with iOS's limits, on a clock the test controls.

### `mocktail` for interaction assertions

`mocktail` (already a dev-dependency) is the right tool when you want to assert
*how* a consumer drives the transport — that it calls `send()` with the expected
message, or `disconnect()` on teardown — or to script a precise sequence on
`incoming`. Use the loopback link for round-trip flow; reach for `mocktail` for
call-level assertions.

---

## Manual verification (needs hardware)

### One phone + a generic BLE tool

A generic BLE app — **nRF Connect** (Android/iOS) or **LightBlue**
(iOS/macOS) — can stand in for the second peer **at the GATT level**, in both
directions:

- **Our app is the host (GATT server / peripheral):** the tool acts as a
  **central** — scan, connect, discover services, subscribe to notifications, and
  write to characteristics. This is the easy, reliable direction.
- **Our app is the joiner (central):** the tool must **advertise as a peripheral**
  exposing the service UUID our app scans for. ⚠️ Tool limits matter here: nRF
  Connect's advertiser is fully featured on **Android** (custom service UUID,
  live-updating advertising data), but on **iOS** it can't set a custom service
  UUID for the advertised peripheral and won't refresh advertising data
  dynamically. So for the "advertise our service" direction prefer **nRF Connect
  on Android**, **LightBlue** (verify the exact peripheral capabilities on your
  device), or simply a second real phone.

The UUIDs to mirror are pinned in
[`GattContract`](../lib/core/transport/ble/gatt_contract.dart) (ADR-0006):
service `e6695a2e-…` (advertised by the host, scanned by the joiner), a **state**
characteristic (host → joiner, `notify`) and an **input** characteristic
(joiner → host, `write`). Standing in for the host, advertise the service UUID
and expose those two characteristics; standing in for the joiner, connect,
subscribe to *state*, and write to *input*.

What this buys you: debugging the connection lifecycle — advertise → discover →
connect → MTU → subscribe/notify → disconnect — and confirming our GATT service
shape. What it does **not** buy you: the tool speaks raw GATT, not our
`PeerMessage` protocol, so it cannot exercise handshake or gameplay. For that you
need two NearPlay builds.

### Two phones

Required for true end-to-end `PeerMessage` exchange, reconnection behaviour, and
the smoke-test runbook (#26). Least-painful loop:

1. **Enable wireless debugging on both devices**, so neither is tethered:
   - Android: `adb pair <host:port>` (Android 11+) then `adb tcpip 5555` /
     `adb connect <ip:port>`.
   - iOS: enable "Connect via network" for the device in Xcode once; thereafter
     `flutter` sees it over Wi-Fi. (Wireless iOS debugging is occasionally
     flaky — fall back to a cable if a session won't attach.)
2. `flutter devices` to get the two device IDs.
3. Run two sessions, one per terminal: `flutter run -d <deviceId>`.
4. Watch both sides at once: `flutter logs -d <deviceId>` per device, or
   `idevicesyslog` / Console.app for iOS. Prefix your own transport logs with the
   role (host/joiner) so two streams are readable side by side.

---

## Logging — watching both sides of a connection

Two layers:

- **The BLE stack:** `bluetooth_low_energy` logs through `package:logging`. Set
  `CentralManager().logLevel` and `PeripheralManager().logLevel` in a debug build.
- **Our protocol:** `PeerConnectionTransport.droppedFrameCount` counts rejected
  frames. They are not logged one by one, because a hostile peer could flood the
  log (ADR-0010).

---

## Recommended dev loop

Work outward from fastest to slowest feedback:

1. **No hardware first.** Drive new logic with unit tests against `fromWire` and
   the loopback link. This is where most bugs are cheapest to catch.
2. **One phone + BLE tool** to validate the GATT layer — that you advertise,
   connect, negotiate MTU, and notify correctly — before involving a second
   build.
3. **Two phones last**, for real end-to-end runs and anything timing- or
   reconnection-dependent (#26).

## Tools to install

- **nRF Connect for Mobile** (Nordic Semiconductor) — Android & iOS — generic BLE
  central, and a virtual peripheral (full custom advertising on Android).
- **LightBlue** (Punch Through) — iOS/macOS — generic BLE central + peripheral
  emulator.
- **Android platform-tools** (`adb`) — wireless two-device debugging.
- **Xcode** — iOS device deployment, network debugging, Console logs.
- Already in the repo: `flutter_test` + `mocktail` (dev-dependencies) for the
  automated path.
