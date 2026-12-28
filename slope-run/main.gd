extends Node3D
## Runs every part in a fixed order each frame, so nothing is ever one frame late.
const PARTS := {
	"controls": "res://core/controls.gd", "world": "res://world/track.gd", "sky": "res://sky/sky.gd", "ball_view": "res://ball/ball_view.gd",
	"shards": "res://world/shards.gd", "fx": "res://fx/fx.gd", "camera": "res://camera/camera.gd", "sound": "res://sound/sound.gd", "ui": "res://ui/ui.gd",
}
const ORDER := ["sky", "ball_view", "shards", "fx", "camera", "sound", "ui"]
const MAX_STEP := 1.0 / 240.0
const FALLEN := 12.0                 ## metres under the track that end the run
var parts := {}
var prof := {}                      ## part -> [total usec, worst usec], filled only while `profiling`
var profiling := false
var _stage := 0
var _wake := 0.0                    ## seconds of gentle start after a continue


func _ready() -> void:
	Game.ball = BallSim.new()
	for n in PARTS:
		var node: Node = load(PARTS[n]).new()
		node.name = n
		parts[n] = node
		if n == "world": Game.world = node
		add_child(node)
	restart()


func restart() -> void:
	Game.world.best_piece = Game.best + 1 if Game.best > 2 else -1
	_put(Game.world.start(Game.world_seed if Game.world_seed else randi()))
	Game.count = 0
	_stage = 0
	Game.revives = 0
	Game.region = 0
	Game.tier = 0
	Game.heat = 0.0
	Game.run_started.emit()


## Carry on from the start of the last platform.
func revive() -> void:
	if not Game.dead: return
	Game.revives += 1
	_put(Game.world.at_start_of(Game.world.safe, 3.0, 0.7))
	_wake = 0.8
	Game.revived.emit()


func _put(s: Dictionary) -> void:
	Game.ball = BallSim.new()
	Game.ball.pos = s.pos
	Game.ball.vel = s.vel
	Game.dead = false


func _process(real_dt: float) -> void:
	real_dt = minf(real_dt, 0.05)
	parts.controls.tick(real_dt)
	_wake = maxf(0.0, _wake - real_dt)
	var dt := 0.0 if Game.paused else real_dt * Game.time_scale * (1.0 - 0.6 * smoothstep(0.0, 0.8, _wake))
	if dt > 0.0:
		Game.time += dt
		var t0 := Time.get_ticks_usec()
		Game.world.update(Game.ball)
		var t1 := Time.get_ticks_usec()
		_simulate(dt)
		if profiling: _log("world", t1 - t0); _log("ball", Time.get_ticks_usec() - t1)
	for n: String in ORDER:
		var t := Time.get_ticks_usec()
		parts[n].tick(dt, real_dt)
		if profiling: _log(n, Time.get_ticks_usec() - t)


func _simulate(dt: float) -> void:
	var b: BallSim = Game.ball
	if Game.dead:
		if not parts.shards.broken: b.step(dt, 0.0, [])      # keeps falling
		return
	var n := ceili(dt / MAX_STEP)
	for i in n:
		b.step(dt / n, Game.steer, Game.world.ramps_near(b.pos))
		if b.ev_landed: Game.landed.emit(0.95 if b.ev_air > 0.7 else 0.8, b.vel.length(), b.pos - b.normal * BallSim.RADIUS, b.normal, b.ev_air)
		if b.ev_launched: Game.launched.emit(b.vel.length(), b.pos)
		if b.hit_wall or Game.world.touched(b.pos) != null:
			_die(false)
			return
	if not b.grounded and b.pos.y < Game.world.floor_y(b.pos.z) - FALLEN and not Game.world.landing.ok:
		_die(true)
		return
	_near_misses(b)
	_count(b)
	if b.pos.length_squared() > 1000.0 * 1000.0:
		var o := b.pos.round()
		Game.off_x += int(o.x); Game.off_y += int(o.y); Game.off_z += int(o.z)
		b.shift(o)
		Game.origin_shifted.emit(o)


func _die(fell: bool) -> void:
	Game.dead = true
	Game.slowmo = false
	if not fell: Game.smashed.emit(Game.ball.pos, Game.ball.vel.length(), false)
	Game.died.emit(fell)
	if not fell:                      # nothing is left to roll
		Game.ball.grounded = false
		Game.ball.vel = Vector3.ZERO


func _count(b: BallSim) -> void:
	var more: int = Game.world.passed(b.pos.z)
	if more > 0:
		Game.count += more
		Game.passed.emit(Game.count)
	if not b.grounded: return
	var s: int = b.ramp.stage
	if s > _stage:                   # into a tunnel: faster
		_stage = s
		Game.boosted.emit(1.0)
		Game.tier = mini(5, s)
		Game.chain_changed.emit(s, Game.tier)
	if s / 3 != Game.region:          # new colours every third time
		Game.region = s / 3
		Game.region_changed.emit(Game.region, "")
	Game.heat = move_toward(Game.heat, minf(5.0, 0.8 + s * 0.6), 0.02)


func _near_misses(b: BallSim) -> void:
	for k in Game.world.blocks:
		if k.home.z < b.pos.z: break
		if k.done or k.tower: continue
		k.done = true
		var d: Vector3 = (b.pos - k.pos) * k.frame
		var side: float = absf(d.x) - k.half.x - BallSim.RADIUS
		if side < 1.8 and d.y < k.half.y and k.up > 0.3: Game.near_miss.emit(clampf(1.0 - side / 1.8, 0.0, 1.0), b.pos - Vector3(signf(d.x) * (side + 1.0), 0, 0))


func _log(n: String, us: int) -> void:
	var a: Array = prof.get_or_add(n, [0, 0])
	a[0] += us
	a[1] = maxi(a[1], us)
