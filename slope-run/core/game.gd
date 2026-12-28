extends Node
## Shared state and events. Autoload "Game". No logic lives here.

signal run_started
signal landed(quality: float, speed: float, pos: Vector3, normal: Vector3, air_time: float)  ## quality 0..1
signal launched(speed: float, pos: Vector3)                     ## the ball left a platform
signal near_miss(closeness: float, pos: Vector3)                ## 0..1, skimmed past a red block
signal released(power: float)
signal boosted(amount: float)
signal smashed(pos: Vector3, speed: float, clean: bool)       ## the ball broke on a red block
signal threaded(pos: Vector3, tightness: float)
signal chain_changed(chain: int, tier: int)
signal chain_dropped(old_tier: int, new_tier: int)
signal catch_ramp(ramp: Ramp)
signal region_changed(index: int, title: String)
signal rival_passed(rival_name: String, we_passed: bool)
signal record_beaten(what: String, value: float)
signal origin_shifted(offset: Vector3)                          ## subtract this from every stored render position
signal paused_changed(on: bool)
signal passed(count: int)                                       ## another part of the course is behind you
signal died(fell: bool)
signal revived

# Input, written by core/controls.gd every frame.
var steer := 0.0          ## -1 left .. +1 right, already smoothed
var heavy := false        ## held (Space / left mouse): on a ramp the ball loads up, in the air it dives
var slowmo := false       ## held: slow motion

# Time. `time` runs with slow motion and stops in pause.
var time := 0.0
var time_scale := 1.0     ## current, smoothed by core/controls.gd
var slow_charge := 1.0    ## 0..1, slow motion left
var paused := false

# Run state, written by score/score.gd.
var dead := false
var revives := 0          ## how often this run was continued
var count := 0            ## parts passed, the score
var best := 0
var chain := 0
var tier := 0             ## 0..5, how hot the run is. Drives speed, sound and glow.
var heat := 0.0           ## smooth 0..5 version of tier
var score := 0.0
var region := 0
var region_blend := 0.0

# World position: true position = world_offset (whole metres, 64-bit) + render position.
var off_x := 0
var off_y := 0
var off_z := 0

# Components, set by main.gd. Any of these may be null while testing alone.
var ball                  ## ball/ball_sim.gd (BallSim)
var world                 ## world/track.gd
var cam: Camera3D
var settings := {"mouse_sens": 1.0, "volume": 0.8, "music": 0.7, "fov": 1.0, "shake": 1.0, "look": 0, "full_screen": true}

var world_seed := 0       ## 0 = a new course every run


func pal() -> Dictionary: ## colours and rules of the current region
	return Regions.LIST[region % Regions.LIST.size()]


func depth() -> float:    ## metres fallen since the start of the world
	return -(float(off_y) + (ball.pos.y if ball else 0.0))


func speed() -> float:
	return ball.vel.length() if ball else 0.0
