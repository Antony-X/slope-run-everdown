extends Node
## Headless numeric proof of the ball: godot --headless --path . res://tests/physics_test.tscn
const Bot := preload("res://tests/bot_controls.gd")
var fails := 0

func check(what: String, ok: bool, info := "") -> void:
	if not ok: fails += 1
	print(("ok   " if ok else "FAIL ") + what + "  " + info)

func ramp(g0: float, g1: float, k: float, curv := 0.0, length := 150.0, hw := 14.0, y := 0.0) -> Ramp:
	var r := Ramp.new()
	r.g0 = g0; r.g1 = g1; r.k = k; r.curvature = curv; r.length = length; r.half_width = hw
	r.origin = Vector3(0, y, 0)
	return r.setup()

func on(r: Ramp, s: float, lat: float, sp: float) -> BallSim:
	var b := BallSim.new()
	var n := r.normal(s, lat)
	b.pos = r.point(s, lat) + n * BallSim.RADIUS
	b.vel = (r.point(s + 0.5, lat) - r.point(s, lat)).normalized() * sp
	b.vel -= n * b.vel.dot(n)
	b.grounded = true; b._rolling = true; b.ramp = r; b.normal = n; b.sl = Vector2(s, lat)
	b.spin = n.cross(b.vel)
	return b

func _ready() -> void:
	_energy(); _shapes(); _rates(); _tunnel(); _below(); _steer(); _launch(); _landing(); _guided(); _surf(); _lip(); if not "quick" in OS.get_cmdline_user_args(): await _random()
	print("FAILS: %d" % fails)
	get_tree().quit(fails)

func _energy() -> void:
	var r := ramp(0.8, 0.0, 0.02)
	var b := on(r, 1.0, 0.0, 60.0)
	var e0 := 0.5 * b.vel.length_squared() + 22.0 * b.pos.y
	var lost := 0.0
	while b.grounded and b.sl.x < 140.0:
		var v0 := b.vel.length()
		b._speed(1.0 / 240.0, 0.0)
		lost += 0.5 * (v0 * v0 - b.vel.length_squared())
		b._roll(1.0 / 240.0, 0.0, 22.0, [], true)
	var e1 := 0.5 * b.vel.length_squared() + 22.0 * b.pos.y + lost
	check("energy", absf(e1 - e0) / e0 < 0.002, "%.1f -> %.1f, speed %.1f" % [e0, e1, b.vel.length()])

func _shapes() -> void:
	for k in [0.0, 0.015, 0.03, -0.8, -1.2]:
		for curv in [0.0, 1.0 / 160.0, -1.0 / 160.0]:
			var r := ramp(0.7, 0.1, k, curv)
			var b := on(r, 2.0, 3.0, 50.0)
			var worst := 0.0; var bump := 0.0; var spin_err := 0.0; var last_v := b.vel
			while b.grounded and b.sl.x < 145.0 and absf(b.sl.y) < 13.9:
				b.step(1.0 / 240.0, 0.0, false, 0.0, [r])
				if not b.grounded: break
				var c := b.pos - b.normal * BallSim.RADIUS
				var q := r.to_local(c)
				worst = maxf(worst, absf(c.y - r.height(q.x, q.y)))
				bump = maxf(bump, (b.vel - last_v).length() * 240.0); last_v = b.vel
				spin_err = maxf(spin_err, absf(b.spin.length() - b.vel.length()))
			check("shape k=%.3f curv=%.4f" % [k, curv], worst < 0.03 and spin_err < 0.05, "gap %.4f m, max accel %.0f, spin error %.3f, ended s=%.0f lat=%.1f v=%.0f" % [worst, bump, spin_err, b.sl.x, b.sl.y, b.vel.length()])

func _rates() -> void:
	var ends := []
	for fps in [60, 144, 360]:
		var r := ramp(0.7, -0.1, 0.02, 1.0 / 200.0)
		var r2 := ramp(0.6, 0.1, 0.02, 0.0, 200.0, 60.0, -80.0)
		r2.origin.z = -120.0
		r2.setup()
		var b := on(r, 2.0, 2.0, 45.0)
		var t := 0.0
		for f in int(3.0 * fps):
			var n := ceili((1.0 / fps) / (1.0 / 240.0))
			for i in n:
				b.step(1.0 / fps / n, sin(t * 3.0) * 0.3, t > 1.0 and t < 1.6, 1.0, [r, r2])
				t += 1.0 / fps / n
		ends.append(b.pos); ends.append(b.vel.length())
	check("frame rate", ends[0].distance_to(ends[4]) < 2.0 and ends[2].distance_to(ends[4]) < 2.0, str(ends))

func _tunnel() -> void:
	var bad := 0
	var rng := RandomNumberGenerator.new(); rng.seed = 5
	for i in 2000:
		var r := ramp(rng.randf_range(0.1, 0.8), rng.randf_range(-0.2, 0.4), [0.02, 0.0, -1.0].pick_random(), rng.randf_range(-1, 1) / 160.0)
		var b := BallSim.new()
		var to := r.point(rng.randf_range(20, 130), rng.randf_range(-12, 12))
		var n := r.normal(r.to_local(to).x, r.to_local(to).y)
		var v := Vector3(rng.randf_range(-1, 1), -1.2, rng.randf_range(-1, 1)).normalized() * 200.0
		if v.dot(n) > -5.0: continue
		b.pos = to - v * 0.2; b.vel = v
		var hit := false
		for f in 100:
			b.step(1.0 / 240.0, 0.0, false, 5.0, [r])
			if b._hr != null: hit = true; break
		if not hit: bad += 1
	check("no tunnelling at 200 m/s", bad == 0, "%d missed" % bad)

func _below() -> void:
	var r := ramp(0.5, 0.2, 0.02, 0.0, 400.0, 30.0)
	var b := BallSim.new()
	b.pos = r.point(30, 0) - Vector3(0, 6, 0); b.vel = Vector3(0, 26, -30)
	var landed := false; var top := -1e9; var jump := 0.0
	for i in 1400:
		var p := b.pos
		b.step(1.0 / 240.0, 0.0, false, 0.0, [r])
		jump = maxf(jump, b.pos.distance_to(p) - b.vel.length() / 240.0)
		var q := r.to_local(b.pos)
		top = maxf(top, b.pos.y - r.height(q.x, q.y))
		if b.ev_landed: landed = true; break
	check("passes up through, lands on top", landed and top > 5.0 and jump < 0.2, "rose %.1f m over it, largest pop %.3f m" % [top, jump])

func _steer() -> void:
	var r := ramp(0.0, 0.0, 0.0, 0.0, 3000.0, 3000.0)
	for sp in [35.0, 70.0, 100.0, 140.0]:
		var b := on(r, 1500.0, 0.0, sp)
		var v0 := b.vel
		b.step(1.0 / 240.0, 1.0, false, 0.0, [])
		var right := b.vel.dot(v0.cross(Vector3.UP).normalized())
		check("steer right at %d" % sp, right > 0.0, "%.0f deg/s, %.0f m/s^2 sideways" % [rad_to_deg(v0.angle_to(b.vel)) * 240.0, right * 240.0])

func _launch() -> void:
	var r := ramp(0.5, -0.1, 0.02)
	for hold in [0.3, 0.95, 1.6, 2.6]:
		var b := on(r, 2.0, 0.0, 40.0)
		var t := 0.0; var power := 0.0; var vy := 0.0
		while t < hold + 0.1 and power == 0.0:
			var before := b.vel.y
			b.step(1.0 / 240.0, 0.0, t < hold, 0.0, [r]); t += 1.0 / 240.0
			power = b.ev_released; vy = b.vel.y - before
		check("release after %.2f s" % hold, power > 0.0 or hold < 0.4, "power %.2f, +%.1f m/s up" % [power, vy])

func _landing() -> void:
	var r := ramp(0.5, 0.5, 0.0, 0.0, 400.0, 40.0)
	var n := r.normal(100, 0); var along := (Vector3(0, 0, -1) - n * Vector3(0, 0, -1).dot(n)).normalized()
	for deg in [3, 8, 20, 35, 60]:
		var b := BallSim.new()
		b.vel = (along * cos(deg_to_rad(deg)) - n * sin(deg_to_rad(deg))) * 80.0
		b.pos = r.point(100, 0) + n * 1.05 - b.vel * 0.12
		b._told = true; b.air_time = 1.0; b._work = 1.0
		var got := -1.0; var at := 0.0; var slip_t := 0.0
		for i in 120:
			b.step(1.0 / 240.0, 0.0, false, 1.0, [r])
			if b.ev_landed: got = b.ev_quality; at = b.vel.length()
			if got >= 0.0 and b.slip > 0.5: slip_t += 1.0 / 240.0
		check("landing at %d deg" % deg, got >= 0.0, "quality %.2f, 80 -> %.0f -> %.0f m/s, slips %.2f s" % [got, at, b.vel.length(), slip_t])

func _guided() -> void:
	for k in [0.02, -1.0]:
		for sp in [35.0, 80.0, 120.0]:
			var r := ramp(0.6, 0.15, k, 1.0 / 160.0, 180.0, 15.0)
			var b := on(r, 2.0, 5.0, sp)
			while b.grounded: b.step(1.0 / 240.0, 0.0, false, 1.0, [r])
			check("hands off k=%.2f v=%d" % [k, sp], b.sl.x > (150.0 if k > 0.0 else 60.0), "left at s=%.0f of 180, lat=%.1f, v=%.0f" % [b.sl.x, b.sl.y, b.vel.length()])

## Steering into the face of a ridge rides along it. Without steering the ball slides off much sooner.
func _surf() -> void:
	for k in [-0.8, -1.2]:
		for sp in [50.0, 80.0, 120.0]:
			for side in [-1.0, 1.0]:
				var rode := []; var out := []
				for steer in [0.0, 0.4, 1.0]:
					var r := ramp(0.6, 0.1, k, side / 220.0, 400.0, 22.0)
					var b := on(r, 2.0, 14.0 * side, sp)
					var y := b.pos.y; var top := 99.0
					while b.grounded and b.ground_time < 5.0:
						b.step(1.0 / 240.0, -side * steer, false, 1.0, [r], 1.0, steer == 0.0 or true)
						if b.grounded: top = minf(top, b.sl.y * side)
					rode.append(snappedf(b.ground_time if b.grounded else b.sl.x / maxf(sp, 1.0), 0.1)); out.append("s=%.0f lat=%.0f top=%.0f v=%.0f fell=%.0f" % [b.sl.x, b.sl.y * side, top, b.vel.length(), y - b.pos.y])
				check("surf k=%.1f v=%d side %d" % [k, sp, side], out[2].begins_with("s=4") or out[2].begins_with("s=39") or rode[2] >= 2.0, "idle | 0.4 | full: " + " | ".join(out))

func _lip() -> void:
	var r := ramp(0.4, 0.0, 0.02, 0.0, 200.0)
	for sp in [60.0, 130.0]:
		var gains := []
		for left in [0.8, 0.2, 0.05, -0.1]:
			var b := on(r, maxf(2.0, 200.0 - sp * 1.6), 0.0, sp)
			b.load = 1.0; b._held = 1.0
			while (r.length - b.sl.x) / b.vel.length() > left and b.air_time < -left: b.step(1.0 / 240.0, 0.0, true, 1.0, [r])
			if left > 0.0:
				while b.grounded and (r.length - b.sl.x) / b.vel.length() > left:
					b.load = 1.0; b._held = 1.0
					b.step(1.0 / 240.0, 0.0, true, 1.0, [r])
			b.load = 1.0
			b.step(1.0 / 240.0, 0.0, false, 1.0, [r])
			gains.append(snappedf(b._push, 0.1))
		check("kick near the lip at %d" % sp, gains[1] > gains[0] + 3.0 and gains[2] > gains[0] + 3.0, "boost when let go 0.8, 0.2, 0.05 s before and 0.1 s after the lip: %s" % [gains])

## Long runs in the real world generator, for every bot and heat.
func _random() -> void:
	for mode in ["idle", "weave", "expert"]:
		for heat in [0.0, 2.0, 5.0]:
			var w: Node = load("res://world/world.gd").new()
			Game.world = w
			Game.off_x = 0; Game.off_y = 0; Game.off_z = 0
			var b := BallSim.new(); Game.ball = b
			add_child(w)
			var s: Dictionary = w.start(); b.pos = s.pos; b.vel = s.vel
			var t := 0.0; var sum := 0.0; var top := 0.0; var slow := 0.0; var slow_max := 0.0; var air := 0.0
			var lands := 0; var q := 0.0; var silk := 0; var rough := 0; var caught := 0; var us := 0; var steps := 0; var pop := 0.0; var longest := 0.0
			var sorted := PackedFloat32Array()
			var angles := []
			while t < 90.0:
				Game.time = t
				Game.steer = 0.0; w.update(1.0 / 120.0)
				var near: Array = w.ramps_near(b.pos)
				var steer := 0.0; var hold := false
				if mode == "weave": steer = sin(t * 0.9) * 0.45; hold = fmod(t, 6.0) > 4.6
				if mode == "expert":
					var o := Bot.expert(b, near); steer = o.x; hold = o.y > 0.5
				for i in 2:
					var p := b.pos; var v := b.vel
					var u := Time.get_ticks_usec()
					b.step(1.0 / 240.0, steer, hold, heat, near)
					us += Time.get_ticks_usec() - u; steps += 1
					pop = maxf(pop, b.pos.distance_to(p) - maxf(v.length(), b.vel.length()) / 240.0)
					if b.ev_landed:
						lands += 1; q += b.ev_quality; angles.append(snappedf(rad_to_deg(asin(b.steep)), 0.1)); silk += int(b.ev_quality > 0.9); rough += int(b.ev_quality <= 0.6); caught += int(b.ramp.kind == 2.0)
				t += 1.0 / 120.0
				var sp := b.vel.length()
				sorted.append(sp)
				sum += sp; top = maxf(top, sp)
				slow = slow + 1.0 / 120.0 if sp < 20.0 else 0.0
				slow_max = maxf(slow_max, slow)
				if not b.grounded: air += 1.0 / 120.0
				longest = maxf(longest, b.air_time)
				if b.pos.length_squared() > 1e6:
					var o2 := b.pos.round()
					Game.off_x += int(o2.x); Game.off_y += int(o2.y); Game.off_z += int(o2.z)
					b.shift(o2); Game.origin_shifted.emit(o2)
			sorted.sort()
			angles.sort()
			print("     angles ", angles)
			check("run %s heat %d" % [mode, heat], slow_max < 2.0 and is_finite(sum), "median %.0f p10 %.0f p90 %.0f top %.0f | air %.0f%% longest %.1fs | %d landings quality %.2f silk %d rough %d rescue %d | pop %.3f | %.1f us/step | depth %.0f" % [sorted[sorted.size() / 2], sorted[sorted.size() / 10], sorted[sorted.size() * 9 / 10], top, air / 0.9, longest, lands, q / maxi(lands, 1), silk, rough, caught, pop, float(us) / steps, Game.depth()])
			w.queue_free(); await get_tree().process_frame
