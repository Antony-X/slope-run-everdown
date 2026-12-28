extends Node
## Largest frame-to-frame change of velocity while rolling, and side edge / start edge clips, over many random ramps.
func _ready() -> void:
	var rng := RandomNumberGenerator.new(); rng.seed = 11
	var stuck := 0; var worst := 0.0; var flick := 0; var nan := 0; var backwards := 0
	for i in 600:
		var rs := []
		for j in 4:
			var r := Ramp.new()
			r.origin = Vector3(rng.randf_range(-40, 40), -40.0 * j, rng.randf_range(-60, 60) - 90.0 * j)
			r.heading = rng.randf_range(-PI, PI); r.curvature = rng.randf_range(-1, 1) / 120.0
			r.length = rng.randf_range(100, 220); r.g0 = rng.randf_range(0.2, 1.6); r.g1 = rng.randf_range(-0.4, 0.4)
			r.half_width = rng.randf_range(8, 24); r.k = rng.randf_range(0.01, 0.03) if rng.randf() < 0.6 else -rng.randf_range(0.6, 1.3)
			r.bank = rng.randf_range(-0.2, 0.2)
			rs.append(r.setup())
		var b := BallSim.new()
		b.pos = Vector3(0, 30, 0); b.vel = Vector3(rng.randf_range(-1, 1), -0.3, rng.randf_range(-1, 1)).normalized() * rng.randf_range(20, 200)
		var changes := 0; var was := false; var slow := 0.0
		for s in 2400:
			var steer := sin(s * 0.01 + i) if i % 2 else 0.0
			b.step(1.0 / 240.0, steer, i % 3 == 0 and s % 700 > 300, float(i % 6), rs)
			if not b.pos.is_finite() or not b.rot.is_finite(): nan += 1; break
			if b.grounded != was:
				changes += 1; was = b.grounded
				if i == 149 and "why" in OS.get_cmdline_user_args(): print(s, " ", b.grounded, " sl ", b.sl, " n ", b.normal, " v ", b.vel, " ramp ", rs.find(b.ramp), " hw ", b.ramp.half_width, " k ", b.ramp.k, " L ", b.ramp.length, " side ", b._hside)
			if b.grounded:
				var c := b.pos - b.normal * BallSim.RADIUS
				var q := b.ramp.to_local(c)
				if absf(q.y) < b.ramp.half_width and b.ground_time > 0.1: worst = maxf(worst, absf(c.y - b.ramp.height(q.x, q.y)))
			slow = slow + 1.0 / 240.0 if b.vel.length() < 15.0 else 0.0
			if slow > 2.0: stuck += 1; break
		if changes > 30:
			flick += 1
			print("flicker run ", i, " changes ", changes)
	print("600 random runs: stuck %d, not finite %d, flickering contact %d, worst gap while rolling %.4f m" % [stuck, nan, flick, worst])
	get_tree().quit()
