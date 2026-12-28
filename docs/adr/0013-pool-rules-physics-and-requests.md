# 0013. Pool house rules, ball physics and client requests

Date: 2026-12-28

## Status
Accepted

## Context
A review of Pool found rules that were wrong, a physics model in which every
ball simply slowed down, and a guest who could only shoot: ball in hand, fouls,
groups and rematches never crossed the link. Fixing these forces three choices
the code cannot explain by itself: which rules to play, how real the balls
should be, and how a client asks for anything other than a shot.

## Decision
1. **House rules, not tournament rules.** The base is WPA 8-ball, simplified for
   two friends:
   - No shot is called, including the 8-ball.
   - Nothing is decided on the break: the table stays open, an 8-ball that drops
     is spotted, and a weak break is not penalised.
   - Every foul gives ball in hand anywhere on the table.
   - Potting the 8-ball early, or on any foul, loses.
   - The break alternates between games.
2. **Balls skid, then roll.** `PoolSimulation` keeps a roll for every ball beside
   the velocity forge2d gives it. Cloth friction pulls the two together, and
   only a ball whose speed matches its roll slows gently. Follow, draw and stop
   shots come out of that rather than being scripted. Side spin is the body's
   own angular velocity. Dimensions are a 7-foot table's, at about 10 cm a unit;
   pockets are slightly generous and the cloth slightly slow, for playing with
   a thumb and without long waits.
3. **Clients send requests inside `input`.** `PoolRequest` has three kinds —
   shot, cue placement, rematch — told apart by a `k` field in the payload, so
   the message types stay fixed (ADR-0005). The host checks each against the
   rules (ADR-0003). It answers a refused request with the true state, batched
   so that a peer cannot turn a flood of requests into a flood of frames.

## Consequences
The rules are quick to learn but will surprise a tournament player. The physics
constants are judged from simulation and need tuning on a phone. Everything
stays deterministic, because the friction model runs inside the fixed step.
Pool's payloads change shape, so both phones need the same build; nothing has
been released, so the wire version stays as it is.
