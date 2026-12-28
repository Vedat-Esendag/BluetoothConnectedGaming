# 0016. Pool shows both players the same live table

Date: 2026-12-28

## Status
Accepted. Adds to 0013; replaces the pocket sizes and the slingshot control
described there and in the code of that time.

## Context
Playing two-device Pool in simulation showed what still kept it from feeling
like one table. The waiting player saw nothing until balls moved. The guest's
balls stepped or eased between 20 frames a second. One drag set both aim and
power, so neither could be fine. Pockets were circles on a solid rail, so balls
rolling past a side pocket fell in and none ever rattled.

## Decision
1. **Aim and power are separate.** Dragging the table turns the cue, more finely
   the slower the finger moves. Pulling a bar sets the power and letting go
   shoots. The cue opens on a legal ball.
2. **The cue is shared, for show only.** The host's cue travels in its state
   frames. The joiner sends an `aim` request ten times a second at most, never
   two at once. Neither affects the rules or the physics.
3. **The guest plays frames back about 70 ms late.** Every frame carries the
   host's clock. `PoolPlayback` moves balls in straight lines between frames and
   releases a frame's news, such as a change of turn, at the moment it belongs
   to. Frames go out at up to 30 a second, and only when something changed.
4. **Both sides announce themselves.** The host sends the table when it opens
   and the joiner sends a `sync` request, so whichever opens last still gets it.
   This allows the host to toss for the first break.
5. **Cushions have gaps and jaws**, with the measurements of the rendered table
   (ADR-0014). `PoolTable.cushions` serves the simulation and the aim line, and
   a change there needs the picture made again.
6. **Break from behind the head string**, with the cue ball placed by the
   breaker. Games won are counted across rematches.

## Consequences
A guest sees everything a little late, but evenly, and their own cue waits just
short of the ball until the host answers, which hides most of it. Straight lines
cut the corner of a fast bounce by a few pixels. State frames grow by some 40
bytes. A real link has not been measured; if 30 frames a second is too many for
it, the transport already drops the older ones and playback covers the gap.
