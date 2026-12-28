extends Node
## Real time streaming check at 150 m/s: godot --headless --path . res://tests/world_fly.tscn. Prints the slowest updates.
var w: Node
var t := 0.0
var us := PackedInt32Array()
var log_: Array = []
func _ready() -> void:
	Engine.max_fps = 360
	Game.ball = BallSim.new()
	w = load("res://world/world.gd").new()
	Game.world = w
	add_child(w)
	w.start()
	Game.ball.vel = Vector3(90, -70, -97)
func _process(dt: float) -> void:
	dt = minf(dt, 0.05)
	t += dt
	Game.time += dt
	var b: BallSim = Game.ball
	b.pos += b.vel * dt
	b.air_time = fmod(t, 3.0)
	w.update(dt)
	for i in 4: w.ramps_near(b.pos)
	if t > 1.0:
		us.append(w.last_us)
		log_.append([w.last_us, snappedf(t, 0.01), w.last_what])
	if b.pos.length_squared() > 1e6:
		var o := b.pos.round()
		Game.off_x += int(o.x); Game.off_y += int(o.y); Game.off_z += int(o.z)
		b.shift(o)
		Game.origin_shifted.emit(o)
	if t > 14.0:
		us.sort()
		log_.sort_custom(func(p, q): return p[0] > q[0])
		print("update us: median %d  p99 %d  max %d  frames %d  chunks %d  pending %d" % [us[us.size() / 2], us[int(us.size() * 0.99)], us[-1], us.size(), w._list.size(), w._pending.size()])
		print(log_.slice(0, 10))
		get_tree().quit()
