extends SceneTree
func _initialize() -> void:
	for base in [Vector3i.ZERO, Vector3i(90000, -40000, 12345)]:
		var cache := {}
		var kept: Array = []
		var n := 0
		var t := Time.get_ticks_usec()
		for x in range(-2, 3): for y in range(-4, 5): for z in range(-2, 3):
			n += 1
			var r := Placement.ramp_at(7, base + Vector3i(x, y, z), base, cache)
			if r: kept.append(r)
		var us := Time.get_ticks_usec() - t
		print("generated ", n, " cells, ", cache.size(), " proposals in ms ", us / 1000)
		var bad := 0; var cross := 0
		for i in kept.size(): for j in range(i + 1, kept.size()):
			var a: Ramp = kept[i]; var b: Ramp = kept[j]
			if a.centre().distance_to(b.centre()) > 420.0: continue
			var lo := INF; var hi := -INF
			for u in 25: for v in 7:
				var p := a.point(a.length * u / 24.0, a.half_width * (v / 3.0 - 1.0))
				var q := b.to_local(p)
				if b.inside(q):
					var d := p.y - b.height(q.x, q.y); lo = minf(lo, d); hi = maxf(hi, d)
			if lo < 0.0 and hi > 0.0: cross += 1
			if lo < 9.0 and hi > -9.0: bad += 1
		# the same cells from another base must give the same ramps
		var c2 := {}; var same := true
		for r: Ramp in kept.slice(0, 20): pass
		for x in range(-2, 3): for z in range(-2, 3):
			var a := Placement.ramp_at(7, base + Vector3i(x, 0, z), base, cache)
			var b := Placement.ramp_at(7, base + Vector3i(x, 0, z), base + Vector3i(3, 3, 3), c2)
			if (a == null) != (b == null) or (a and absf(a.length - b.length) > 1e-6): same = false
		print("cells %d  ramps %d (%.0f%%)  crossing %d  closer than 9 m %d  %.3f ms per cell  same from elsewhere %s" % [n, kept.size(), 100.0 * kept.size() / n, cross, bad, us / 1000.0 / n, same])
	quit()
