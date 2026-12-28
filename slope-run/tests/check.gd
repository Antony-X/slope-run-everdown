extends Node
## Rides through many courses and looks at the geometry: does every block stand on its platform, does nothing overlap,
## is there room beside every tower, and is exactly what exists drawn (no ghosts of old parts)?
## Needs a real renderer, tests/check.sh runs it off screen.
var bad := {"block off its platform": 0, "platforms overlap": 0, "tower in the track": 0, "towers overlap": 0, "ghosts": 0, "drawn wrong": 0}
var pairs := {}                  ## parts whose platforms overlap -> metres
var n := [0, 0, 0]
var most := [0, 0, 0, 0]
var w: Node
var b: BallSim


func _ready() -> void:
	get_window().unfocusable = true
	DisplayServer.window_set_position(Vector2i(-6000, 0))
	var first := 1
	for a in OS.get_cmdline_user_args(): if a.begins_with("seed="): first = int(a.trim_prefix("seed="))
	w = load("res://world/track.gd").new()
	add_child(w)
	Game.world = w
	b = BallSim.new()
	var t0 := Time.get_ticks_msec()
	var km := 0.0
	var runs := 0
	while Time.get_ticks_msec() - t0 < 35000:
		var s: Dictionary = w.start(first + runs)
		runs += 1
		b.pos = s.pos
		b.vel = s.vel
		for i in 420:
			b.pos.z -= 30.0
			km += 0.03
			for r: Ramp in w.ramps:
				if r.to_local(b.pos).x > 0.0:
					b.ramp = r
					b.pos.x = r.origin.x
					b.pos.y = r.height(clampf(r.to_local(b.pos).x, 0.0, r.length), 0.0)
			b.grounded = true
			b.vel = Vector3(0, -80, -80)
			Game.time += 0.4
			w.update(b)
			if b.pos.length() > 1000.0:
				var o := b.pos.round()
				b.shift(o)
				Game.origin_shifted.emit(o)
				_look()
			elif i % 30 == 0: _look()
	print("CHECK %d courses, %.0f km, looked at %d platforms, %d blocks, %d towers. Most at once %s of %s. Wrong: %s" % [runs, km, n[0], n[1], n[2], most, [w.RAMPS, w.BLOCKS, w.TOWERS, w.TUBES], bad])
	if not pairs.is_empty(): print("CHECK overlaps, metres: ", pairs)
	get_tree().quit()


func _look() -> void:
	for k in w.blocks:
		if k.tower:
			for t in w._towers:
				var d: Vector3 = (t[1] - k.pos).abs()
				if d.x < t[2].x * 0.5 + k.half.x and d.z < t[2].z * 0.5 + k.half.z: bad["towers overlap"] += 1
			for r: Ramp in w.ramps:
				if absf(k.pos.z - r.origin.z + r.length * 0.5) < k.half.z + r.length * 0.5 and absf(k.pos.x - r.origin.x) < k.half.x + r.half_width + absf(r.bend) + 2.0: bad["tower in the track"] += 1
			continue
		n[1] += 1
		var foot: Vector3 = k.home - w._n * (w.TALL - w.SUNK) * 0.5
		var ok := false
		for r: Ramp in w.ramps:
			var q := r.to_local(foot)
			if r.inside(q, 0.1) and absf(foot.y - r.height(q.x, q.y)) < 0.05 and absf(q.y) + k.half.x <= r.half_width + (0.1 if k.swing <= 0.0 else -k.swing + 0.3): ok = true
		if not ok: bad["block off its platform"] += 1
	for i in w.ramps.size():
		n[0] += 1
		var a: Ramp = w.ramps[i]
		for j in range(i + 1, mini(i + 8, w.ramps.size())):
			var c: Ramp = w.ramps[j]
			if a.tube == c or c.tube == a: continue
			var z := minf(a.origin.z, c.origin.z) - maxf(a.origin.z - a.length, c.origin.z - c.length)
			var x := minf(a.origin.x + a.half_width, c.origin.x + c.half_width) - maxf(a.origin.x - a.half_width, c.origin.x - c.half_width)
			if z > 0.01 and x > 0.01:
				bad["platforms overlap"] += 1
				var who := "%s and %s" % [w.names.get(a.piece, "start"), w.names.get(c.piece, "start")]
				pairs[who] = maxf(pairs.get(who, 0.0), z)
		for t in w._towers:
			var d: Vector3 = (t[1] - a.point(a.length * 0.5, 0.0)).abs()
			if d.x < t[2].x * 0.5 + a.half_width + 4.0 + absf(a.bend) * 0.5 and d.z < t[2].z * 0.5 + a.length * 0.5: bad["tower in the track"] += 1
	for i in w._towers.size():
		n[2] += 1
		for j in range(i + 1, mini(i + 14, w._towers.size())):
			var p: Array = w._towers[i]
			var q: Array = w._towers[j]
			var d: Vector3 = (p[1] - q[1]).abs()
			if d.x < (p[2].x + q[2].x) * 0.5 and d.z < (p[2].z + q[2].z) * 0.5: bad["towers overlap"] += 1
	_drawn(w._ramp_mm, w.ramps.map(func(r): return [r.id % w.RAMPS, r.origin]), 0)
	_drawn(w._block_mm, w.blocks.map(func(k): return [k.slot, k.pos]), 1)
	_drawn(w._tube_mm, w._tubes.map(func(t): return [t[0], t[1].origin]), 3)
	_drawn(w._tower_mm, w._towers.map(func(t): return [t[0], t[1]]), 2)


func _drawn(mm: MultiMesh, live: Array, which: int) -> void:
	most[which] = maxi(most[which], live.size())
	var on := 0
	for i in mm.instance_count: on += int(mm.get_instance_transform(i).origin.y > -9000.0)
	bad["ghosts"] += absi(on - live.size())
	for l in live: if not mm.get_instance_transform(l[0]).origin.is_equal_approx(l[1]): bad["drawn wrong"] += 1
