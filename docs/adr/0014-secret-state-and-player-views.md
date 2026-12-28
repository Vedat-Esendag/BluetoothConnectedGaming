# 0014. Secret state is sent as one view per player

Date: 2026-12-28

## Status
Accepted

## Context
In Pass the Cup only the player holding the cup may see the dice. Pool and Coin
Flip send the whole game state to the guest, because nothing in them is secret.
Doing that here and hiding the dice on the guest's screen would still put them
on the guest's phone, where a changed app could read them.

## Decision
1. **The host builds a view for each player.** `CupMatch` holds the dice, and
   `viewFor(seat)` returns only what that player may know. A view is the only
   game state that crosses the link.
2. **The host's own screen uses a view too**, so it cannot show the guest's dice
   by mistake.
3. **Every action names the step it answers.** The host refuses an action for an
   earlier step, so a late tap cannot land on a new turn. It answers refused
   actions with the current view, batched as in ADR-0013.
4. **The guest asks for a view when its screen opens.** Nothing is sent
   continuously, so a first view that arrived too early would otherwise never
   be repeated.

## Consequences
A guest cannot cheat by reading its own memory or the messages. A host still
could, because its phone rolls and holds the dice; that is accepted for a game
between friends in the same room (ADR-0003). Preventing it would need both
phones to commit to their randomness, which this game does not justify.

Later games with secrets, such as Land Grab, should follow the same shape. The
code stays inside Pass the Cup until a second game needs it.
