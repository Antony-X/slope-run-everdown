class_name Placement
## Which ramp stands in which cell, with a guarantee that no two ramps cross or come too close.
## Every cell proposes one ramp. It is kept only if it conflicts with no proposal of higher priority nearby.
## That depends on nothing but the seed and the cell, so the world is the same from every direction and after every return.

const CELL := Vector3i(230, 74, 230)   ## metres
const REACH := Vector3i(2, 4, 2)       ## how many cells away a proposal can still conflict
const CLEAR := 15.0                    ## metres of free height between two surfaces
const SIDE := 5.0                      ## extra metres around a ramp's outline


static func rnd(seed_: int, c: Vector3i, i: int) -> float:
	var h: int = (c.x * 73856093) ^ (c.y * 19349663) ^ (c.z * 83492791) ^ (seed_ * 2654435761) ^ (i * 1640531527)
	h = (h ^ (h >> 15)) * 0x2c1b3c6d & 0x7fffffffffff
	h = (h ^ (h >> 12)) * 0x297a2d39 & 0x7fffffffffff
	h = h ^ (h >> 15)
	return float(h & 0xffffff) / 16777216.0


## A slowly turning direction shared by neighbours, so ramps line up into routes instead of a pile.
static func flow(seed_: int, c: Vector3i) -> float:
	var q := Vector3(c) / Vector3(5.0, 7.0, 5.0)
	var b := Vector3i(q.floor())
	var f := q - Vector3(b)
	f = f * f * (Vector3.ONE * 3.0 - 2.0 * f)
	var v := Vector2.ZERO
	for i in 8:
		var o := Vector3i(i & 1, (i >> 1) & 1, i >> 2)
		var w := (f.x if o.x else 1.0 - f.x) * (f.y if o.y else 1.0 - f.y) * (f.z if o.z else 1.0 - f.z)
		v += Vector2.from_angle(rnd(seed_, b + o, 99) * TAU) * w
	return v.angle()


## The proposal of a cell, with its origin relative to the corner of `base` (keeps 32-bit positions exact far away).
static func propose(seed_: int, c: Vector3i, base: Vector3i, ridge := 0.3) -> Ramp:
	var r := Ramp.new()
	r.id = (c.x * 73856093) ^ (c.y * 19349663) ^ (c.z * 83492791)
	var kind := rnd(seed_, c, 1)
	r.length = lerpf(170.0, 300.0, rnd(seed_, c, 2))
	r.heading = flow(seed_, c) + (rnd(seed_, c, 3) - 0.5) * 1.5
	r.curvature = (rnd(seed_, c, 4) - 0.5) * 2.0 / 210.0
	r.g0 = lerpf(0.42, 0.72, rnd(seed_, c, 5))
	r.g1 = lerpf(-0.10, 0.16, rnd(seed_, c, 6))
	r.half_width = lerpf(15.0, 24.0, rnd(seed_, c, 7))
	if kind < ridge:
		r.kind = 1.0
		r.k = -lerpf(0.75, 1.15, rnd(seed_, c, 8))
	else:
		r.k = lerpf(0.012, 0.024, rnd(seed_, c, 8))
		r.bank = (rnd(seed_, c, 9) - 0.5) * 0.3
	r.hue = rnd(seed_, c, 10)
	r.setup()
	var at := Vector3(rnd(seed_, c, 11), rnd(seed_, c, 12), rnd(seed_, c, 13))
	r.origin = Vector3.ZERO
	r.origin = Vector3((c - base) * CELL) + at * Vector3(CELL) - r.centre()
	return r


static func conflict(a: Ramp, b: Ramp) -> bool:
	return _cuts(a, b) or _cuts(b, a)


static func _cuts(a: Ramp, b: Ramp) -> bool:
	var above := false
	var below := false
	for i in 13:
		var s := a.length * i / 12.0
		for j in 5:
			var p := a.point(s, a.half_width * (j * 0.5 - 1.0))
			var q := b.to_local(p)
			if q.x < -SIDE or q.x > b.length + SIDE or absf(q.y) > b.half_width + SIDE: continue
			var d := p.y - b.height(clampf(q.x, 0.0, b.length), clampf(q.y, -b.half_width, b.half_width))
			if absf(d) < CLEAR: return true
			if d > 0.0: above = true
			else: below = true
	return above and below


## The ramp of cell c, or null. `cache` maps Vector3i -> [Ramp, priority, centre, radius] relative to `base`. Use one cache per thread.
static func ramp_at(seed_: int, c: Vector3i, base: Vector3i, cache: Dictionary, ridge := 0.3) -> Ramp:
	var me: Array = _entry(seed_, c, base, cache, ridge)
	for x in range(-REACH.x, REACH.x + 1):
		for z in range(-REACH.z, REACH.z + 1):
			for y in range(-REACH.y, REACH.y + 1):
				if x == 0 and y == 0 and z == 0: continue
				var o: Array = _entry(seed_, c + Vector3i(x, y, z), base, cache, ridge)
				if o[1] <= me[1]: continue
				var d: Vector3 = o[2] - me[2]
				if d.x * d.x + d.z * d.z > (o[3] + me[3]) * (o[3] + me[3]): continue
				if absf(d.y) > o[4] + me[4] + CLEAR: continue
				if conflict(me[0], o[0]): return null
	return me[0]


static func _entry(seed_: int, c: Vector3i, base: Vector3i, cache: Dictionary, ridge: float) -> Array:
	if cache.has(c): return cache[c]
	var r := propose(seed_, c, base, ridge)
	var mid := r.centre()
	var rad := maxf(mid.distance_to(r.point(0.0, 0.0)), mid.distance_to(r.point(r.length, 0.0))) + r.half_width + SIDE
	var tall := maxf(absf(r.point(0.0, 0.0).y - mid.y), absf(r.point(r.length, 0.0).y - mid.y)) + absf(r.profile(r.half_width)) + absf(r.profile(-r.half_width))
	var e := [r, rnd(seed_, c, 0), mid, rad, tall]
	cache[c] = e
	return e
