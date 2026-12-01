# Crowd performance: reference numbers (task #590)

The baseline before the crowd work of #588: N monsters out at once, how the
frame time splits. Rerun the bench after each change and compare to these.

## The bench
`tests/bench_web.gd` with `mobs=N`: no waves, N unkillable skeletons (wave 8
stats) out at once, half around the mage, half anywhere on the map; the mage
walks in a circle and does not cast (`cast=1` to cast). Measured over the run
minus its first 3 s, then each piece timed alone over the final crowd.

```console
# native (needs a display: Xvfb is enough, the GPU renders through Vulkan)
godot --path . --rendering-driver vulkan --rendering-method mobile \
  --script tests/bench_web.gd -- mobs=1000 seconds=20 quality=high
# + net=enet: a second headless Godot joins over ENet on localhost (coop host)
# web: an export with run/main_loop_type="BenchWeb" (class_name in the script),
# GODOT_CONFIG.args = ["--", "mobs=1000", "seconds=25", "quality=high"]
node tools/bench_web.mjs http://127.0.0.1:8590/m1000.html 380
```

Lines it prints at the end:
- `BENCH split`: per frame, averaged: `process` (every `_process`, the
  monsters' bodies, the UI, the scene's own work), `physics` (one physics
  tick: `Horde._physics_process`...), `xK steps` (physics ticks per frame:
  60 Hz, capped at 8 by the engine), `net` (`multiplayer.poll`: the
  synchronizers, spawns, RPCs), `rcpu`/`rgpu` (the renderer).
- `BENCH physics`: the enemies' `_physics_process` over one tick, and its
  pieces: `way` (`Arena.way`, as often as `_steer` calls it), `apart`
  (`Horde._bucket` + `Horde._apart`; before #592 `Arena.neighbours` +
  `Arena.apart`), `slide` (`Arena.slide`), `rest`.
- `BENCH anim`: the bosses' `AnimationPlayer.advance` and bone update (the
  CPU side of skinning; every body before #591), the bodies' `_process`
  (`Horde._process`: posing every crowd instance) and the crowds' upload.

## Machine
Linux, GTX 1050 Ti, Godot 4.7.2. Native: Vulkan Mobile on the GPU (the
project's gl_compatibility has no GPU on this headless box: its X is Xvfb,
llvmpipe only). Web: headless Chromium 1255, WebGL 2 (gl_compatibility) through
ANGLE/Vulkan on the same GPU; the web has no GPU timer (`rgpu` 0) and draws no
shadows at `high`.

## Native (Vulkan Mobile)
```
mobs  fps    frame   process  physics/tick x steps  rcpu   rgpu
   0  108    9.3ms    9.1ms    3.1ms x0.6           0.5    5.8
 200   29   34.1ms   20.0ms   10.1ms x2.0           1.6   11.5
 500  5.5  183ms     37.4ms   21.7ms x8             3.5   19.2
1000  2.7  366ms     61.7ms   41.4ms x8             6.4   28.6
3000  0.8  1252ms   114ms    146ms   x8            16.3   35.2
```
Enemies' physics, one tick:
```
mobs  enemies  way   apart  slide  rest
 200    6.3    0.7    2.2    1.1   2.3
 500   17.4    1.6    7.0    3.0   5.8
1000   37.1    3.1   15.6    6.0  12.4
3000  138      8.3   66.6   19.8  43.2
```
Animation per frame (advance + bones, on screen, 1 in 3 frames) and the
bodies' `_process` (`Monster3D.follow`...):
```
mobs  on screen  anim    bodies' _process
 200     154     0.6ms   1.8ms
 500     372     1.4ms   4.9ms
1000     629     2.8ms   9.7ms
3000    1428     9.0ms  25.6ms
```

## Web (WebGL 2, Chromium)
```
mobs  fps    frame   process  physics/tick x steps  rcpu
   0   57   17.6ms    8.3ms    5.4ms x1.1           2.0
 200  11.7  85.2ms   18.3ms   13.1ms x5.1           3.8
 500   4.0  253ms    36.1ms   28.1ms x8             7.5
1000   2.0  504ms    63.4ms   54.9ms x8            16.5
3000   0.6  1773ms  630ms    216ms   x8            68.4
```
```
mobs  enemies  way   apart  slide  rest   anim/frame  bodies' _process
 200    7.7    0.8    3.2    1.3   2.4      0.9ms       2.4ms
 500   21.1    1.9    9.2    3.4   6.5      1.7ms       5.6ms
1000   45.6    3.8   21.8    7.6  12.5      3.2ms      14.8ms
3000  180.5   11.7   98.7   26.3  43.9      8.6ms      46.0ms
```

## Network (native, ENet on localhost, one client)
```
mobs  host poll  host sent   client frame (headless)  client poll
 200   0.50ms    149 KB/s    6.9ms (vsync-bound)      0.12ms
1000   2.48ms     85 KB/s*  17.9ms                    0.12ms
```
*the host ran at 2.3 fps: the synchronizers send once per host frame, so the
bandwidth follows the host's frame rate (~29 B per monster per frame at 200).

## What it says
1. **The physics spirals first.** One tick of the enemies costs ~37 µs per
   monster natively (~45 µs on the web). Once a frame lasts longer than a
   tick (16.7 ms: already at 200, process alone is 20 ms), the engine runs
   several ticks per frame to catch up, each tick lengthens the frame, up to
   its cap of 8: the frame time explodes (500: 8 x 21.7 = 174 of the 183 ms).
2. In a tick, `apart` (neighbours + push apart) is the biggest piece (~40-50 %),
   then the rest of `_physics_process` (~30 %), `slide` (~15 %), `way` (~6-9 %).
   `apart` grows faster than linearly (2.2 -> 66.6 ms for 15x the monsters):
   the crowd around the mage packs the neighbour buckets.
3. Rendering is not the wall yet: the GPU 11.5 -> 35 ms natively (200 -> 3000),
   the renderer's CPU 1.6 -> 16 ms (68 on the web at 3000, one draw per mesh:
   ~3.5 draws per monster on the web, plus shadows natively).
4. Animation is cheap (≤ 9 ms at 3000, thanks to on-screen-only and 1 frame in 3);
   the bodies' `_process` costs ~3x more. `process` grows ~5 ms per 100
   monsters, of which this bench attributes only a third (bodies + animation):
   the rest is the engine's own per-node work (the 3D nodes' transforms...).
5. Network: the host's `multiplayer.poll` stays small (2.5 ms at 1000), a
   client applying the crowd far less than the host simulating it.

# The bodies on the GPU (task #591)

Every monster but the bosses is now an instance of its look's `MonsterCrowd`
(`game/monster_crowd.gd`): one `MultiMesh` per look, skinned in the vertex
shader (`game/crowd.gdshaderinc`) from a texture of bone matrices, a row per
frame at 30 fps (GPU Gems 3 ch. 2, "Animated Crowd Rendering": bone matrices,
not vertex positions, so a look's texture is ~70 x 400 texels; its moves are
baked once, at its first body). Per instance: the transform (lean, squash,
rise), `COLOR` (hit flash, status tint), `INSTANCE_CUSTOM` (move, frame, the
row it blends from and the blend, or the dissolve). Bosses keep their
skeleton. The renders match the skinned ones (every look, walking, attacking,
dying, frozen, dissolving: < 1 % of pixels off, the particles).

## Stress bench, native (same machine and command as above)
```
mobs  fps    frame   process  physics/tick x steps  rcpu        rgpu
 200  29.4   34.1ms   19.8ms   10.1ms x2.0     0.54 (1.6)   12.9 (11.5)
 500  5.0   200ms     54.5ms   23.0ms x8       0.57 (3.5)   41.6 (19.2)
1000  2.8   360ms     58.3ms   42.2ms x8       0.59 (6.4)   37.7 (28.6)
3000  0.8  1236ms    102ms    160ms   x8       0.66 (16.3)  61.5 (35.2)
```
(in brackets: before). The physics still sets the frame; the renderer's CPU
falls to ~0.6 ms at any count, the bodies' `_process` by ~40 % (5.1 ms at
1000, 14.1 at 3000), the crowds' instances cost 1.7 ms at 1000.

## The bodies alone (`tests/bench_bodies.gd`, no physics: what drawing costs)
```
mobs   fps (before)  bodies' cpu    rcpu          rgpu          draws
 200   96.1 (92.3)   0.24 (0.96)   0.24 (1.23)    6.3 (4.5)      78 (466)
1000   28.7 (25.3)   1.09 (4.44)   0.61 (7.31)   26.9 (18.0)    346 (2334)
3000   10.1 (8.4)    3.16 (13.1)   1.67 (28.3)   77.0 (49.1)   1012 (7000)
1000 shadows=0: 55.6 (39.8) fps, rgpu 10.6 (7.6)
```
The CPU's share is gone (draws: the auras' particles and lights now, a few
per look for the bodies); the GPU pays instead: it skins every vertex of every
body in each pass (the view and the moon's two shadow cascades) every frame,
where the skinned bodies were skinned once, one frame in three. On the web
(WebGL 2) the renderer's CPU was the heavier side (68 ms at 3000): not
measured here, `tools/bench_web.mjs` stalled before the run on this box (the
build of before too).

# No shadows in a big crowd; no impostors (task #595)

Impostors (sprites for the far bodies) were the next step if drawing still
held back thousands. It does not: the physics does (above, 160 ms a tick at
3000, x8). And what drawing costs is mostly the shadow cascades re-skinning
every body. So above 300 bodies drawn (every crowd), the crowds cast no
moon shadow, again under 250 (`MonsterCrowd.SHADOWS_OFF/ON`). Bodies alone:
```
mobs   fps (before)   rgpu (before)
 200   98.9 (96.1)     6.3 (6.3)    shadows still on
1000   49.9 (28.7)    12.7 (26.9)
3000   19.8 (10.1)    32.3 (77.0)
```
Impostors: only once the physics holds thousands and the GPU is the wall again.

# Enemies in arrays (task #592)

No node per enemy any more: `Horde` (`game/horde.gd`) keeps them all in
packed arrays (position, hp, radius, speed, knock, cooldowns, statuses as
power/time slots and a bit mask...), moves them in one loop per physics tick
and poses their bodies straight into their look's `MonsterCrowd`, uploaded in
one buffer per crowd (`RenderingServer.multimesh_set_buffer`). The push apart
reads a grid of the map's 32 px cells built by a counting sort each tick (flat
arrays, no dictionary). A `Horde.Foe` is a handle (index + cold data: kind,
spells, timers) for the spells, main.gd and the HUD, freed once the enemy is
gone. Coop: spawns and deaths go by reliable RPC (a newcomer gets the
roster), positions, hp and status bits in snapshots of 64 enemies a packet,
instead of a `MultiplayerSynchronizer` per enemy.

## Stress bench, native (same machine and command; base: the code before, rerun the same session)
```
mobs  fps (base)    frame (base)     process  physics/tick x steps (base)   rgpu
 200  35.9 (30.7)   27.9 (32.6)ms   19.0ms    8.4ms x1.7 (10.0 x2.0)       13.0
1000  3.9 (2.9)    256 (342)ms      51.5ms   28.7ms x8   (42.8 x8)         31.7
3000  1.3 (0.9)    760 (1140)ms    102.9ms   84.3ms x8  (147.3 x8)         62.1
```
The enemies' tick alone (`BENCH physics`, one tick timed at the end):
```
mobs  enemies (base)   way    apart (base)   slide   rest
 200   4.7 (6.2)       0.7    0.7 (2.2)      1.2     2.1
1000  25.0 (30.4)      3.1    4.1 (14.5)     6.3    11.5
3000  82.7 (112.3)    10.2   15.9 (60.2)    21.0    35.6
```
Headless (no renderer: the simulation alone), 1000: physics a tick 39.2 ->
26.9 ms, frame 272 -> 200 ms, process 6.9 -> 6.0 ms.
- The push apart is no longer the big piece (60 -> 16 ms at 3000): the grid
  is linear, the dictionary of buckets grew with the crowd packed round the
  mage. `rest` (the AI, statuses, touch, the look's heading and hits on
  every enemy, ~11 µs each) is the biggest now, then `slide`; the physics
  still spirals past ~250 monsters (several ticks a frame, up to 8).
- The bodies' `_process` is about the same (4.8 ms at 1000, 18.5 at 3000):
  each instance is still posed in GDScript; the upload costs 0.04-0.07 ms
  (it was 1.6-4.3 ms of `set_instance_*` calls).
- `process` with the renderer (52-103 ms) is mostly not the horde's: headless
  it is 6 ms at 1000.

## Network (native, ENet on localhost, one client, 200 monsters)
```
          host poll  host sent   host fps   client frame  client poll
base      0.45ms     160 KB/s    28-29      6.9ms         0.10ms
horde     0.06ms     125 KB/s    35-37      6.9ms         0.07ms
```
About 17 bytes per enemy per host frame (id, position, hp, status bits);
the node count of the scene falls by ~600 at 200 enemies (1930 -> 1320).

# Thousands of enemies in coop (task #596)

The snapshots of #592 sent every enemy's id, position and hp as 32-bit
values (plus its status byte) every host frame: ~19 bytes an enemy a frame,
so the bandwidth followed the host's frame rate (1000 enemies at 60 fps:
~1.2 MB/s to each peer).

Lockstep (Age of Empires, "1500 Archers on a 28.8": only the players'
commands sent, every peer simulating everything) is out: the simulation is
floats, and the web build (WASM) and native ones do not round alike, the
AIs draw random numbers, and every peer would pay the host's physics (the
wall already, 84 ms a tick at 3000). Snapshot compression instead (Gaffer on
Games, "Snapshot Compression"), in `Horde._pack` / `Horde._snap`:
- **20 Hz** (`SEND_DT`), whatever the host's frame rate; peers glide each
  enemy to its last position over a bit more than that (`goal`, `glide`), at
  once past `JUMP` (a teleport); the host sends whether it walks (`moving`),
  so its body's walk does not flicker between two snapshots.
- **Only what changed** since it was last sent: a position moved more than
  `STILL` (0.5 px), an hp, its status bits; each enemy anyway once a
  second (`REFRESH`, staggered by id), which mends a lost packet.
- **Quantized**: position in 1/16 px on a u16 each (the map is 2304 px),
  ids sorted and sent as gaps (a varint: one byte), one byte of status
  bits and flags; hp a f32 only when it changed.

A moving enemy costs 6 bytes, a still one nothing but its refresh.

## Measured (native, ENet on localhost, headless, mobs=N: half still, half walking)
```
mobs  before                         after
 200  533 KB/s at 145 host fps       43 KB/s total; snapshots 20 KB/s (4.9 B an enemy a snapshot)
1000   89 KB/s at 4.5 host fps       32 KB/s total; snapshots 6.1 B an enemy a snapshot
3000   -                             snapshots 6.1 B an enemy a snapshot
```
Per peer at a 60 fps host: before ~19 B x 60 = ~1.1 KB an enemy a second;
after ~6 B x 20 = ~120 B: **~9x less** (1000 enemies: ~120 KB/s, 3000:
~370 KB/s). The client's `multiplayer.poll` stays ~0.05 ms. `BENCH snap`
lines (tests/bench_web.gd, net=enet) print the snapshot bytes alone.

Not done (in order of gain, if the bandwidth bites again):
- per peer, the enemies far from its mage at a lower rate (Gaffer's
  priority accumulator): needs a packet per peer;
- positions as 8-bit deltas against the last snapshot the peer acked:
  6 -> 4 bytes a moving enemy, needs acks;
- spawns carry their whole stats dictionary (~300 B, a boss ~560 B, by
  reliable RPC): a wave of 1000 is ~300 KB, spread over the wave.

# Spatial grid queries (task #593)

`Horde.near(at, reach)` reads the enemies' 32 px grid (rebuilt on demand once
one moved, came or went): a bolt's hit sweep, zones, cones, the beam's target
and the tentacles' obstacles no longer go through the whole crowd. The map has
no solid circle: `Arena.slide`'s loop over them is empty, its polygons were
already bucketed. `tests/bench_mobs.gd [-- mobs]` (headless, native):
```
mobs  200 hit searches: grid / whole crowd (the way before)
 220  0.96 / 16.8 ms
1000  1.40 / 82.6 ms
3000  2.1 / 239-284 ms
```
A hit search through the grid is ~10 µs at any crowd (17x faster at 220,
~115x at 3000).

Tried and dropped: boids' separation (Reynolds 1987: each enemy steering out of
the ones within 1.5x their touching distance, up to half its walk speed). Its
wider reach cost 20-27% of the enemies' physics at 3000 (84 -> 102-108 ms a
frame; 96 at 1.25x) and on screen (`tests/shot.gd ... enemies=skeleton:80
walk=1`) the crowd round the mage looked the same: the push apart already
keeps them from piling up, and all of them heading for one point pack them
anyway.

# One flow field for the crowd (task #594)

Every enemy used to walk its own `Arena.way`: a line-of-sight check to its
mage, then down a BFS field to its mage's cell, cutting diagonals with more
line-of-sight checks (~15 µs a call, every 2-6 ticks an enemy). Now
(Emerson, "Crowd Pathfinding and Steering Using Flow Field Tiles", Game AI
Pro; Treuille et al., "Continuum Crowds", 2006) `Horde._flow` walks one
field per size class to every mage standing (`Arena.flow`: a Dijkstra on
Dial's buckets over the 24 px grid, 8 ways at costs 5/7, no corner cut,
flat arrays), once every `FLOW_EVERY` (6) ticks, each size on its own tick:
~3.7 ms a field natively, whatever the crowd. Each enemy reads it
(`Arena.down`, ~2.8 µs): straight at its mage when the field's way is about
the straight line's length and the next cell that way is nearer by the
field, else to the centre of its cheapest neighbouring cell. Bosses keep
their own `Arena.way` (one at their size), pickups too.

## Headless, native, base rerun the same session (`tests/bench_web.gd mobs=N`)
```
mobs  physics/tick (base)   enemies (base)   way (base)
1000  26.6 (26.9)ms         21.8 (23.8)      1.67 (2.91)
3000  75.8 (80.8)ms         70.7 (75.6)      3.61 (8.09)
```
`way` was already a small piece (6-10 % of a tick): the tick gains 1-6 %.
The field is ~4 ms a walk in one tick out of 6 (a spike, not spread):
if it shows on the web, walk it a slice of the grid a tick.

# Hordes of thousands (task #597)

The enemies' tick was ~23 µs an enemy natively (GDScript: way, push apart,
slide, the AI and the look): 1000 of them already cost 26 ms a tick, past a
frame, and the engine ran up to 8 ticks a frame to catch up (1-4 fps).
- **Sliced ticks** (`Horde.SLICE`, `SLICE_MAX`): past 150 enemies each one
  ticks one physics frame in k (k = n / 150, up to 4), staggered by id, with
  k x delta; bosses every frame. On the host its body is drawn between where
  it stood before its last tick and after it (`last`, `since`): no stutter
  at 15 Hz. A move is slid in steps under the enemy's radius (`Arena.slide`
  pushes out, it does not sweep: a knock at k=4 is 60 px), but a doom flies.
- **At most `APART_MAX` (6) overlaps** an enemy gets out of in a tick: in the
  crowd packed round the mage, the push apart halves.
- **Off-screen crowd bodies** only run their clock (`_pose`).
- **`Horde.FX_MAX` (60)** crowd bodies wear effects (auras, a burning one's
  light, statuses' particles); past it their tint alone shows them. A horde
  wave of burning skeletons had one light and its particles each: the
  renderer's CPU 26 -> 4 ms at 1100.
- **Spawns gated by the host's own tick** (`main.gd`): no monster comes out
  while `Horde.tick_ms` (smoothed) is past `Horde.BUSY` (8 ms) or 3000 are out
  (`ALIVE_MAX`): a machine holds what it can, the wave pours in as it dies.
- **`physics/common/max_physics_steps_per_frame=3`** (was 8): an overloaded
  machine slows the game down instead of spiralling to a few fps.
- O(n) a frame gone: spell targeting (`SpellBody.nearest_enemy`, every tick
  for homing) asks the grid at 160 then 640 px before the whole crowd; the
  HUD's boss bar and the music's boss reads `Horde.bosses()`; its crowd count
  `Horde.near`.

## Stress bench (mobs=N, native; base: before, same machine)
```
            headless                     Vulkan (Xvfb, GTX 1050 Ti)
mobs  fps (base)    frame (base)       fps (base)   frame   rgpu
1000  105 (5.3)     9.5 (189) ms       17.7 (4.1)   57 ms   18.4
2000  17.4          58 ms  x3 steps    10.3         97 ms   26.7
3000  12.1 (1.7)    82 (592) ms        7.2 (1.4)   139 ms   37.5
```
The enemies' tick (all of it, one tick): 7.8 ms at 1000, 15.3 at 2000, 21.4
at 3000 (69 before): ~7 µs an enemy alive, ~28 µs a ticking one.

## A real horde wave (wave=38: 2074 skeletons, the mage casting)
Headless the gate holds ~1170 out (BUSY), 43-145 fps. Rendered (Vulkan, Xvfb,
other benches running on the box): ~1100 out at 12-17 fps, the GPU at
13-25 ms (3-7 M primitives) and `process` ~40 ms: on this box the renderer is
the wall past ~350 bodies (35 fps), as for the stress run's 200 before.

## Gameplay (game/run.gd, main.gd)
Waves grow with the wave: `Run.more(w)` = 1.5 + 0.15 w (x1.65 at wave 1, x6 at
30, x10.5 at 60; a horde wave 1300 at 28, 2074 at 38, 4162 at 58), a boss's
escort as before. Each monster is worth `Run.share(w)` = 1.5 / more(w) of
one before: its XP comes at that chance, its drops (gold, mana, life) are
that much rarer (grimoires and scrolls are dealt by the wave, whatever its
size), its health and damage x its square root. A wave brings the same XP and loot on average; its whole health grows
by the other root (x2 at wave 30), each blow weakens: area spells pay.

Not done: the per-enemy cost is GDScript's (slide ~8 µs, push apart ~5, way
~5 a ticking enemy); more would take native code (a GDExtension, built for
the web too) or threads (the web export has none).
