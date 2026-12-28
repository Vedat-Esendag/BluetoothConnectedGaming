# 0014. A quiet iPhone shell and rendered game objects

Date: 2026-12-28

## Status
Accepted

## Context
Vedat asked for "an iPhone Apple feeling" with the games themselves realistic,
and approved pictures of it. The dark "felt and brass" theme was never chosen,
and Pool was drawn as flat circles on which solids and stripes looked alike.

A realistic table needs soft shadows, cloth and polished balls. Those can be
drawn in real time with a 3D engine, or rendered beforehand. Balls have to roll,
so a fixed picture of each is not enough.

## Decision
1. **The shell looks like iOS.** System font, white background, one blue for
   what can be tapped. Frosted glass is kept to controls and sheets that float
   over a picture or a game, as Apple's guidelines ask. Light only, for now.
2. **Each game supplies its own picture.** `MiniGameDescriptor` gains `tagline`,
   `artwork` and `backdrop`, so the shell still knows nothing about any game.
3. **What stands still is rendered beforehand.** Blender scripts in `tool/art/`
   make the table, cue, coins and menu pictures. The app ships only the results.
4. **Balls are lit by a fragment shader**, `shaders/pool_ball.frag`. It draws
   the number and stripe for whichever way the ball is turned.
5. **Rolling is only for show.** Snapshots carry positions, not rotation, and
   stay that way. Each phone turns the balls by how far they moved, in
   `PoolBallMotion`, and nothing there feeds back into the simulation. The two
   phones may show different numbers facing up (ADR-0003 is about the state of
   the game, which this is not).
6. **Pictures live in normal git, not Git LFS.** They total under half a
   megabyte, and a clone without LFS would build an app with no table. Sound and
   fonts keep their LFS rule.
7. **iPhones are portrait only.** The table is upright and the controls are laid
   out round it. iPad orientations are unchanged.

## Consequences
- No 3D engine and no new Dart dependency; the art adds about half a megabyte.
- Changing the table's proportions means rendering it again. The sizes are
  written down on both sides: `PoolArt`, the shader and `tool/art/`.
- Rendering needs Blender's Python package, which is not needed to build or test
  the app.
- A new game needs a rendered object as well as code.
- The look was checked in rendered test images, not on a phone. The shader's
  speed and colour on a real iPhone still need a look.
