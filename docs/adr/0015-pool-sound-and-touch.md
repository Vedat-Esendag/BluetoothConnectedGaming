# 0015. Pool's sound and touch

Date: 2026-12-28

## Status
Accepted

## Context
Pool looked real and was silent. A click has to come with the hit it belongs to,
at the loudness of that hit, and a break needs many at once. Flutter has no
sound of its own beyond a system click.

## Decision
1. **`flutter_soloud` plays the sounds.** It holds them in memory, mixes many
   voices, takes a volume for each, and is what Flutter's own guide uses for
   game sound. `audioplayers` is made for playing single tracks. A player of our
   own in Swift would cover iOS only and could not be tested here. The optional
   Xiph decoders are left out, since we ship plain WAV.
2. **The table says what happened, `PoolFeedback` decides how it feels.** The
   game emits `PoolTableEvent`s: a kind of contact and a strength. Sounds of one
   kind keep a short distance unless the next is louder, so a break is not one
   burst of noise. Stronger contacts also tap the phone.
3. **Respect the phone.** The iOS audio session is `ambient`: the mute switch
   silences the game and the player's own music keeps playing.
4. **Sound is never needed.** If the engine does not start, Pool plays without
   it. Nothing is conveyed by sound alone.
5. **The sounds are made by a script**, `tool/art/sounds.py`, so there is no
   recording to license. They are small enough for normal git, like the
   pictures (ADR-0014).

## Consequences
- One more native dependency, compiled by each platform's build. The first build
  takes about a minute longer.
- The sounds are synthetic and were tuned by measurement, not by ear. They need
  listening to on a phone. Real recordings can replace the files by name.
- A widget test has no speaker, so tests give `PoolFeedback` a mock.
