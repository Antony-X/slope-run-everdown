extends SceneTree
## Off the side and back: rolls over the edge, keeps steering out for a while, then steers back. Does it get back on, and how far was it out?
func _init() -> void:
	var r := Ramp.new()
	r.length = 9000.0
	r.v0 = 60.0
	r.v1 = 60.0
	r.origin = Vector3(0, 0, 0)
	for steer_out: float in [1.0, 0.5]:
		for hold: float in [0.0, 0.1, 0.2, 0.3, 0.4, 0.5]:
			var b := BallSim.new()
			b.pos = r.point(5.0, 9.0) + Vector3.UP * BallSim.lift(r.slope(5.0, 9.0))
			b.vel = Vector3(0, -60, -60)
			b.grounded = true
			b.ramp = r
			var out := 0.0
			var low := 0.0
			var t := 0.0
			var gone := -1.0
			var back := -1.0
			while t < 5.0:
				b.step(1.0 / 360.0, steer_out if gone < 0.0 or gone < hold else -1.0, [r])
				t += 1.0 / 360.0
				var q := r.to_local(b.pos)
				out = maxf(out, absf(q.y) - 10.0)
				low = minf(low, (b.pos.y - r.height(q.x, q.y)) - BallSim.lift(r.slope(0, 0)))
				if not b.grounded: gone = maxf(gone, 0.0) + 1.0 / 360.0
				elif gone >= 0.0:
					back = gone
					break
			print("out %.1f, steers back after %.1f s: %s  widest %.1f m, lowest %.1f m" % [steer_out, hold, "back on after %.2f s" % back if back > 0.0 else "FELL", out, low])
	quit()
