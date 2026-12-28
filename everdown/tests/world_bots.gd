extends Node
## Headless bots over minutes of game time: godot --headless --path . res://tests/world_bots.tscn -- mins=4 fps=360
var sim_done := false
var last_air := 0.0
var air := PackedFloat32Array()
var qual := PackedFloat32Array()
var speeds := PackedFloat32Array()
var on := [0, 0, 0]          ## field, catch, extra
var top := 0.0
func _ready() -> void:
	var mins := 3.0
	var fps := 360.0
	var only := ""
	for a in OS.get_cmdline_user_args():
		var kv := a.split("=")
		if kv[0] == "mins": mins = float(kv[1])
		if kv[0] == "bot": only = kv[1]
		if kv[0] == "fps": fps = float(kv[1])
	var w: Node = load("res://world/world.gd").new()
	Game.ball = BallSim.new()
	Game.world = w
	add_child(w)
	for bot in ["weave", "expert", "idle", "turner", "diver"] if not only else only.split(","):
		await play(w, bot, mins * 60.0, 1.0 / fps)
	get_tree().quit()

func play(w: Node, bot: String, secs: float, dt: float) -> void:
	var t0 := Time.get_ticks_msec()
	var s: Dictionary = w.start()
	var start_ms := Time.get_ticks_msec() - t0
	var b := BallSim.new()
	Game.ball = b
	b.pos = s.pos; b.vel = s.vel
	Game.heat = 2.5
	air.clear(); qual.clear(); speeds.clear(); on = [0, 0, 0]
	var us := PackedFloat32Array()
	var slow := 0.0
	var catches := [0]
	var c := func(_r): catches[0] += 1
	Game.catch_ramp.connect(c)
	var t := 0.0
	var step := 0
	var wish := 0.0
	var flick := 0
	var seen: Ramp = null
	var grow := 0
	while t < secs:
		t += dt; step += 1
		Game.time += dt
		Game.steer = 0.0; Game.heavy = false
		match bot:
			"weave": Game.steer = sin(t * 0.9) * 0.45; Game.heavy = fmod(t, 6.0) > 4.6
			"seek":
				if b.grounded: Game.steer = clampf(b.sl.y * -0.05, -1, 1)
			"turner":
				if step % int(8.0 / dt) == 1: wish = randf() * TAU
				Game.steer = clampf(angle_difference(atan2(b.vel.x, -b.vel.z), wish) * 2.0, -1, 1)
			"expert":
				var o: Vector2 = load("res://tests/bot_controls.gd").expert(b, w.ramps_near(b.pos))
				Game.steer = o.x; Game.heavy = o.y > 0.5
			"diver": Game.heavy = not b.grounded and b.air_time > 0.3
		var u0 := Time.get_ticks_usec()
		w.update(dt)
		us.append(Time.get_ticks_usec() - u0)
		if w.landing.ok and w.landing.ramp != seen:
			seen = w.landing.ramp
			if not b.grounded: flick += 1
		var n := ceili(dt * 240.0)
		for i in n:
			b.step(dt / n, Game.steer, Game.heavy, Game.heat, w.ramps_near(b.pos), float(Game.pal().gravity), true)
			if b.ev_landed:
				if b.ev_air > 0.15:
					air.append(b.ev_air); qual.append(b.ev_quality)
					var k: int = 0 if b.ramp.kind != 2.0 else 1
					on[k] += 1
		if b.pos.length_squared() > 1000.0 * 1000.0:
			var o := b.pos.round()
			Game.off_x += int(o.x); Game.off_y += int(o.y); Game.off_z += int(o.z)
			b.shift(o)
			Game.origin_shifted.emit(o)
		if b.vel.length() < 15.0: slow += dt
		if step % 60 == 0: speeds.append(b.vel.length())
		if step % 8 == 0:
			await get_tree().process_frame     # let workers and the renderer keep up, as they do at real speed
			while w._pending.size() > 0 and not w._pending.all(func(x): return WorkerThreadPool.is_task_completed(x.task)): await get_tree().process_frame
	Game.catch_ramp.disconnect(c)
	air.sort(); us.sort(); speeds.sort(); qual.sort()
	if air.is_empty(): air.append(0); qual.append(0)
	print("%-7s start %d ms | air med %.2f p95 %.2f max %.2f s | landings/min %.0f REAL %.0f%% field %d catch %d (grown %d) | quality med %.2f p10 %.2f | speed p5 %.0f med %.0f p95 %.0f | slow %.1f s | depth %.0f | landing changes/landing %.2f | update us med %.0f p99 %.0f max %.0f | chunks %d ramps/chunk %.1f" % [
		bot, start_ms, air[air.size() / 2], air[int(air.size() * 0.95)], air[-1], air.size() / secs * 60.0, 100.0 * on[0] / maxf(1, on[0] + on[1]), on[0], on[1], catches[0],
		qual[qual.size() / 2], qual[qual.size() / 10], speeds[speeds.size() / 20], speeds[speeds.size() / 2], speeds[int(speeds.size() * 0.95)], slow, Game.depth(),
		float(flick) / air.size(), us[us.size() / 2], us[int(us.size() * 0.99)], us[-1], w._list.size(), w._list.map(func(x): return x.ramps.size()).reduce(func(p, q): return p + q) / float(w._list.size())])
