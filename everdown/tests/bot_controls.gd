extends Node
## Stands in for the player in tests. bot=weave | idle | expert.
var mode := ""

func tick(_dt: float) -> void:
	if mode == "":
		mode = "weave"
		for a in OS.get_cmdline_user_args():
			if a.begins_with("bot="): mode = a.trim_prefix("bot=")
	Game.slowmo = false
	match mode:
		"none": pass                 # the test itself steers
		"idle":
			Game.steer = 0.0
			Game.heavy = false
		"expert":
			var o := expert(Game.ball, Game.world.ramps_near(Game.ball.pos))
			Game.steer = o.x
			Game.heavy = o.y > 0.5
		_:
			Game.steer = sin(Game.time * 0.9) * 0.45
			Game.heavy = fmod(Game.time, 6.0) > 4.6


## What a good player would do: x = steer, y = 1 to hold. Also useful for rivals.
static func expert(b: BallSim, ramps: Array) -> Vector2:
	var sp := maxf(b.vel.length(), 1.0)
	if b.grounded:
		var r := b.ramp
		var dir := r.dir_flat(b.sl.x)
		var sgn := signf(b.vel.dot(dir))
		if sgn < 0.0 and sp < 80.0:             # going up: turn round
			return Vector2(-signf(b.vel.dot(dir.cross(Vector3.UP))), 0.0)
		var want := dir * sgn - dir.cross(Vector3.UP) * clampf(b.sl.y * 0.03, -0.4, 0.4)
		var left := (r.length - b.sl.x if sgn > 0.0 else b.sl.x) / sp
		var hold := left < 1.25 and left > 0.03 and sgn > 0.0
		return Vector2(clampf(_turn_to(b.vel, want) * 4.0 + r.curvature * sp * sgn, -1.0, 1.0), float(hold))
	# In the air: pick the best ramp we can reach and line up with it.
	var best: Ramp = null
	var best_score := -1e9
	var best_q := Vector2.ZERO
	var best_t := 0.0
	for r: Ramp in ramps:
		if r.kind == 1.0: continue
		var fall := b.pos.y - r.origin.y + r.drop(r.length * 0.3)
		if fall < 2.0: continue
		var t := (b.vel.y + sqrt(b.vel.y * b.vel.y + 44.0 * fall)) / 22.0
		var p := b.pos + Vector3(b.vel.x, 0, b.vel.z) * t
		var q := r.to_local(p)
		var off := maxf(0.0, maxf(-q.x, q.x - r.length * 0.7)) + maxf(0.0, absf(q.y) - r.half_width * 0.6)
		var at := clampf(q.x, 0.0, r.length)
		var fit := Vector3(b.vel.x, 0, b.vel.z).normalized().dot(r.dir_flat(at))
		var sine := absf((b.vel - Vector3(0, 22.0 * t, 0)).normalized().dot(r.normal(at, 0.0)))
		var score := fit * 30.0 - sine * 60.0 - off * 1.2 - t * 12.0
		if score > best_score:
			best_score = score; best = r; best_q = q; best_t = t
	var flat := Vector2(b.vel.x, b.vel.z).length()
	if best == null: return Vector2(0.0, float(b.vel.y > -flat * 0.55 and b.air_time > 0.2))
	var s := clampf(best_q.x, 10.0, best.length * 0.6)
	var aim := best.point(s, 0.0) - b.pos
	aim.y = 0.0
	var line := best.dir_flat(s)
	var mix := clampf(1.0 - best_t / 1.2, 0.0, 1.0)
	var turn := _turn_to(b.vel, aim.normalized().lerp(line, mix))
	var fits := b.vel.normalized().dot(best.normal(s, 0.0)) > (-0.02 if best.kind == 2.0 else -0.1)
	var dive := b.air_time > 0.2 and (fits or (best_t > 1.0 and b.vel.y > -flat * 0.55))
	return Vector2(clampf(turn * 3.0, -1.0, 1.0), float(dive))


static func _turn_to(v: Vector3, want: Vector3) -> float:
	return Vector2(v.x, v.z).angle_to(Vector2(want.x, want.z))
