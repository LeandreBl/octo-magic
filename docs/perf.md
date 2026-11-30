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
  tick: `enemy.gd _physics_process`...), `xK steps` (physics ticks per frame:
  60 Hz, capped at 8 by the engine), `net` (`multiplayer.poll`: the
  synchronizers, spawns, RPCs), `rcpu`/`rgpu` (the renderer).
- `BENCH physics`: the enemies' `_physics_process` over one tick, and its
  pieces: `way` (`Arena.way`, as often as `_steer` calls it), `apart`
  (`Arena.neighbours` + `Arena.apart`), `slide` (`Arena.slide`), `rest`.
- `BENCH anim`: `AnimationPlayer.advance` of every body and the skeletons'
  bone update (the CPU side of skinning), scaled to what one frame does
  (on screen only, every 2nd/3rd frame in a crowd: `Monster3D.advance`).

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
