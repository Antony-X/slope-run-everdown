# Everdown: how the parts fit together
A glowing ball surfs an endless field of ramps. Any direction, always down, no death, very fast, very responsive.

**The feel.** "It follows my orders, it is in my hands." Every loss of speed is the player's own readable mistake and never an impossible
situation. Falling is a route: you always land somewhere lower and carry on. Fast and competitive. Rewards come in waves, not constantly.

**Loop.** Land (Silk > 0.9, Clean > 0.6, Rough) -> hold Space to load the ball over about 1 s -> let go near the lip to launch (up to +9 m/s,
early = little, held over 1.8 s = it leaks away) -> steer in the air, hold to dive -> land. Good landings raise `Game.tier` 0..5; a rough one drops one tier.

**Order each frame** (main.gd): controls, world.update, ball steps, then tick(dt, real_dt) on score, rivals, sky, ball_view, fx, camera, sound, ui.
`dt` is game time (0 in pause, smaller in slow motion). `real_dt` is wall time. Each part is a Node (extends Node3D or Node) made with `.new()`;
build children in `_ready()`. No `_process`, no .tscn needed. State and signals: core/game.gd. Ramp maths: core/ramp.gd. Colours: core/regions.gd.

**Units.** Metres, seconds. Forward is -Z. Ball radius 1. Speeds 30 to 140 m/s.
**Render origin moves.** Anything that stores a position must handle `Game.origin_shifted(o)`: subtract o. World-space particles must survive it.
**Shader globals** (written by sky.gd every frame, `global uniform`): g_up g_mid g_down g_face g_line g_edge g_alt (vec4 source_color), g_haze, g_heat,
g_speed, g_time, g_ball (vec3), g_land_pos, g_land_time, g_land_quality.

**World API** used by others: `start()`, `ramps_near(p) -> Array[Ramp]`, `landing` {ok,pos,normal,time,ramp}, `path` (predicted points), `update(dt)`.
World sets `Game.region` and `Game.region_blend` and emits `region_changed`, `catch_ramp`.

**Speed budget: 2.78 ms a frame, all parts together.** Main thread per part under 0.15 ms. No allocation storms, no loading, no shader compiles,
no node creation while playing: build pools in `_ready()`. Never use Godot physics bodies.

**Testing.** `bash tests/run.sh OUTDIR "2,5,9"` plays by itself off screen and saves screenshots. Look at them.
