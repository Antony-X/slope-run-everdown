extends Node3D
## Runs every component in a fixed order each frame, so nothing is ever one frame late.
const PARTS := {
	"controls": "res://core/controls.gd", "world": "res://world/world.gd", "sky": "res://sky/sky.gd",
	"gates": "res://gates/gates.gd",
	"score": "res://score/score.gd", "rivals": "res://rivals/rivals.gd", "ball_view": "res://ball/ball_view.gd",
	"fx": "res://fx/fx.gd", "camera": "res://camera/camera.gd", "sound": "res://sound/sound.gd", "ui": "res://ui/ui.gd",
}
const ORDER := ["gates", "score", "rivals", "sky", "ball_view", "fx", "camera", "sound", "ui"]
const MAX_STEP := 1.0 / 240.0
var parts := {}
var prof := {}            ## part -> [total usec, worst usec], filled only while `profiling`
var profiling := false
var _target: Ramp         ## the ramp the ball is about to land on, lit up by world/ramp.gdshader
var _target_on := 0.0

func _ready() -> void:
	Game.ball = BallSim.new()
	for n in PARTS:
		if ResourceLoader.exists(PARTS[n]):
			var node: Node = load(PARTS[n]).new()
			node.name = n
			parts[n] = node
			if n == "world": Game.world = node
			add_child(node)
	if not parts.has("camera"):
		Game.cam = Camera3D.new()
		Game.cam.far = 6000.0
		add_child(Game.cam)
	restart()

func restart() -> void:
	var s: Dictionary = Game.world.start()
	Game.ball = BallSim.new()
	Game.ball.pos = s.pos
	Game.ball.vel = s.vel
	Game.chain = 0; Game.tier = 0; Game.heat = 0.0; Game.score = 0.0
	Game.run_started.emit()

func _process(real_dt: float) -> void:
	real_dt = minf(real_dt, 0.05)
	if parts.has("controls"): parts.controls.tick(real_dt)
	var dt := 0.0 if Game.paused else real_dt * Game.time_scale
	if dt > 0.0:
		Game.time += dt
		var t0 := Time.get_ticks_usec()
		Game.world.update(dt)
		var t1 := Time.get_ticks_usec()
		_simulate(dt)
		_light_target(dt)
		if profiling: _log("world", t1 - t0); _log("ball", Time.get_ticks_usec() - t1)
	for n: String in ORDER:
		if parts.has(n):
			var t := Time.get_ticks_usec()
			parts[n].tick(dt, real_dt)
			if profiling: _log(n, Time.get_ticks_usec() - t)
	if not parts.has("camera"):
		var b: BallSim = Game.ball
		var f := Vector3(b.vel.x, 0, b.vel.z).normalized()
		Game.cam.position = b.pos - f * 11 + Vector3.UP * 5
		Game.cam.look_at(b.pos + f * 20 + Vector3.DOWN * 3)

func _light_target(dt: float) -> void:
	var next: Ramp = Game.world.landing.ramp if Game.world.landing.ok and not Game.ball.grounded else null
	if next != _target:
		_target_on = move_toward(_target_on, 0.0, dt * 8.0)
		if _target_on == 0.0 or _target == null: _target = next
	elif next != null:
		_target_on = move_toward(_target_on, 1.0, dt * 5.0)
	RenderingServer.global_shader_parameter_set(&"g_target_on", _target_on)
	if _target != null: RenderingServer.global_shader_parameter_set(&"g_target", _target.origin)


func _simulate(dt: float) -> void:
	var b: BallSim = Game.ball
	b.stream = Game.world.stream_at(b.pos)
	var n := ceili(dt / MAX_STEP)
	for i in n:
		b.step(dt / n, Game.steer, Game.heavy, Game.heat, Game.world.ramps_near(b.pos), float(Game.pal().gravity), bool(Game.settings.assist))
		if b.ev_landed: Game.landed.emit(b.ev_quality, b.vel.length(), b.pos - b.normal * BallSim.RADIUS, b.normal, b.ev_air)
		if b.ev_released > 0.0: Game.released.emit(b.ev_released)
		if b.ev_launched: Game.launched.emit(b.vel.length(), b.pos)
	if b.pos.length_squared() > 1000.0 * 1000.0:
		var o := b.pos.round()
		Game.off_x += int(o.x); Game.off_y += int(o.y); Game.off_z += int(o.z)
		b.shift(o)
		Game.origin_shifted.emit(o)


func _log(n: String, us: int) -> void:
	var a: Array = prof.get_or_add(n, [0, 0])
	a[0] += us
	a[1] = maxi(a[1], us)
