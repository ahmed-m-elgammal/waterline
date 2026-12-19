# present — the dressed screens (parked before it was built)

This directory was opened to dress the two Waterline screens in the agreed look. Ali stopped the art
until the whole thing is applied end to end and reviewed for logic and performance faults, so what is
here is the light and the thinking, not the screens. Nothing in the game reads this directory yet.

`world_light.gd` is the only code: one function that turns a room's authored palette
(`data/art/art_refs.json`) into the world's colours. It is written the way the rest of the decision
was written down here so the next pass does not have to rediscover it.

## The look, decided, from the three concept frames

The frames are the agreement: `Waterline-01-The-World`, `02-The-Two`, `03-The-Moment`. What they say,
and what a screen has to obey:

- **Cold above, warm below, and nothing else.** Above the water the light is pale cream sky, blue-grey
  haze, glass water, and stone that reads as a silhouette. The only warm light above is a lantern a
  player hung. Below the water there is no sky at all; the wall keeps the wet stone's hue and loses
  most of its value, and every warm thing below is the lamp. If a surface screen is warm or an under
  screen is cold, the idea is broken.
- **The same water seen twice.** One number, `water`, read as the flood level against the quay above
  and as the chamber's own surface below. `world_light.surface_waterline()` and `under_waterline()`
  are the same idea with two amplitudes: at full flood the quay is at the water's edge and the chamber
  is brim full above its ceiling line; drained, the quay stands clear and the chamber is a film on the
  floor. Both are functions of the projection's own `water` / `pressure`, never of the sim.
- **Depth is not a grid.** A uniform lattice reads as a board game whatever colour it is. The plan was
  one oblique floor per layer: row `y` maps to a screen line with perspective compression
  (`y^1.5`), cell width scales with depth (0.74 far to 1.0 near), and every cell is a trapezoid with a
  front lip. Blocked cells become vertical mass standing on the floor, so the room has a silhouette
  and the camera has air in front of it. The frames' own trick is used for the rest: layered skyline
  in haze, a foreground that goes nearly black, and grain over everything.
- **One world from two sides, checkable.** Both layers use the *same* cell-to-screen mapping, so a
  cell is the same place above the water as below it. The surface deck's far edge and the under
  ceiling line sit at the same height, which is what makes the pair read as one picture cut in two
  when the screens are placed one over the other, and as one room when they are side by side.
- **The under screen has to make distance feel like distance.** The walk from the brake to the stairs
  is the game's bet, so the under camera does not follow the body and does not lean: the room stays
  where it is and the body crosses it. The surface camera leans into the step and settles.

## What would have been drawn from the sim, and what would have been art

Drawn from a projection and nothing else: the deck and the walls (the view's `blocked`), the plank
(the crossing cell that is *not* in `blocked`), gate opening, shaft loading, water level, the surface
player's cell, the landing and a committed repair, hung lanterns, the nook, the under player's
station, the brake, taut/slack and torque at each station, and the cage's word. Since this was written
the projection grew three fields that a dressed screen has to draw: `channels` (`held` of `required`,
surface only), `span` (shut, open, weighted, cleared, on both sides because it is one bridge), and
`read` (the diver's own private read, under only). The greybox draws all three; a dressed screen that
draws none of them is drawing a game a player cannot act in.

Art, declared as art: skyline, haze, grain, ripple lines, pilings, pots and plants, crates, pipes, the
greenhouse's structure, the figure's silhouette, the lantern's flicker, the stair treads, and the
sway's amplitude. The greenhouse's warm base light is art; how much warmer it gets with `met` and
`nook` is a fact.

## Two things that block the next pass, found before any of it was drawn

1. **`src/feel/cage.gd` cannot run against main's projection.** It takes `lift_window` and `lift_due`
   off the under actor and expects the sim's own words (`available`), while main's projection maps
   those words to the body's (`open`, `swaying`, `gone`) and carries neither number. Half of this is
   fixed: `sway` is on main now, on the under side, and the greybox draws it, so the cage's motion is
   a projected number rather than an art choice. What is still missing is the two sim numbers, and a
   renderer still draws the cage from the projected word plus `sway` and not from the window itself.
2. **`lane/feel/movement` (b9b76a0) is 25 commits behind main**, merge-base `e068390`. Its sim change
   adds `lift_window` to the lift that main has since replaced with a tide: on main the cage arrives on
   its own cadence, stands for a dwell, and `lift_due` means something else. The merge is small (2
   commits, 13 files, +1178/-7) but `_advance_lift` is a semantic conflict, not a textual one.

## The nine plan frames (22:30, for Ali's approval)

`scenes/plan.tscn` renders the whole spine, open to end, one PNG per screen:

```
GODOT=/path/to/godot tools/plan_frames.sh              # all nine into /tmp/plan
GODOT=/path/to/godot tools/plan_frames.sh 4 /tmp/plan/04.png
```

Every frame that shows the room is a frame of a real projection at a real tick of the CI proof run
(`stage.gd` wraps the session in a recorder and runs `src/greybox/scenario.gd` through it, so nothing
is staged for the picture). Every frame that shows a screen the game does not have yet says `DRAWN` in
its corner, and is drawn from the data that screen would read: the town store for the town, the
ending record for the end.

- Real, off the run: 03 the pair (tick 0), 04 the room (tick 151), 05 the beat (tick 145), 06 the
  lantern (tick 373).
- Drawn: 01 launch, 02 matching, 07 the town between rooms, 08 the end, 09 the next pair. 08's words
  are the ending module's own output for this run, not copy written for the picture.

These are blocked-in on purpose. Flat masses, one light above and one below, and the shapes a player
has to be able to name. Nothing here is a build.

## The launch screen

`scenes/launch.tscn` is a real screen: it boots the registry, opens the town store, and draws the town
that store describes. Every block is a room in the rotation and it is lit only if that room is mended,
so a fresh install is a dark town and the only warm thing on the screen is the button.

```
godot --path . res://scenes/launch.tscn -- --out /tmp/launch.png
```

Zoom and centre are the only camera controls on the town, so the matching screen later is the same
drawing closer rather than a second drawing.
