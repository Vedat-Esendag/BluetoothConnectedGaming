# 0014. Secret drawings stay on their phone until both are locked in

Date: 2026-12-28

## Status
Accepted

## Context
In Land Grab both players draw a loop on the same map in secret. Pool and Coin
Flip send the whole game state to the guest, because nothing in them is secret.
Sending a drawing early and merely not showing it would still put it on the
other phone, where a changed app could read it. That holds in both directions:
the host needs the guest's loop to score the round, but not before the host has
finished drawing.

The rules also need a meaning for "the smaller loop", which wins the treasure
inside both. By area, a thin line snaking past every treasure would be tiny and
win them all.

## Decision
1. **The host builds a view for each player.** `LandMatch.viewFor(seat)` returns
   only what that player may know. A view is the only game state that crosses
   the link, and the host's own screen uses one too.
2. **Locking in and handing over are two steps.** `LockIn` says only that a
   player is done. Once both have said so, each phone hands over its loop, and
   the host shows both at once in the reveal. No drawing leaves its phone while
   the other player can still draw.
3. **Every action names the step it answers.** The host refuses one for an
   earlier step, so a late message cannot land on a new round. It answers
   refused actions with the current view, batched as in ADR-0013.
4. **The guest asks for a view when its screen opens**, because nothing is sent
   continuously and an early first view would never be repeated.
5. **The shorter line wins shared treasure.** Loops are whole map units, so both
   phones agree on every one, and equally long loops leave shared treasure with
   nobody.

## Consequences
The guest never receives the host's loop until its own is handed over. A changed
host app can still cheat: once the guest is locked in, it can claim that both
are, receive the guest's loop, and only then draw its own. That is accepted
between friends in the same room (ADR-0003). Preventing it would need both phones to commit to a hash of their
loop, and a hashing dependency this game does not justify.

Each phone runs its own 15-second clock, so the phones' clocks need not agree.
The host does not enforce the time, and a guest with a changed app could take
longer.

A simulation of random maps with near-best play supports rule 5. If shared
treasure goes to nobody, circling everything is always the right choice. If it
goes to the shorter loop, the best play is a mix of about eleven different
loops on a map of eight treasures.
