extends SceneTree
## Placement check, no window: godot --headless --path . --script res://tests/overlap.gd
## Looks at every ramp within 900 m of several places and counts pairs whose surfaces cross or almost touch.
const GAP := 7.0        ## metres of clear height a ball needs between two surfaces
func _initialize() -> void:
	await process_frame
	var G = root.get_node("Game")
	var B = load("res://ball/ball_sim.gd")
	var world = load("res://world/world.gd").new()
	G.world = world
	G.ball = B.new()
	root.add_child(world)
	var total := 0; var bad := 0; var crossing := 0; var examples := []
	for place in [Vector3.ZERO, Vector3(5000, -3000, 2000), Vector3(-40000, -9000, 70000), Vector3(300000, -52000, -1000)]:
		G.off_x = int(place.x); G.off_y = int(place.y); G.off_z = int(place.z)
		G.region = maxi(0, int(-place.y / 2200.0)) % 5
		var s: Dictionary = world.start() if place == Vector3.ZERO else {"pos": Vector3.ZERO, "vel": Vector3(0, -5, -30)}
		G.ball.pos = s.pos; G.ball.vel = s.vel
		for i in 90:
			world.update(1.0 / 60.0)
			await process_frame
		var rs: Array = world.ramps_within(Vector3.ZERO, 900.0) if world.has_method("ramps_within") else world.ramps_near(Vector3.ZERO)
		total += rs.size()
		for i in rs.size(): for j in range(i + 1, rs.size()):
			var a = rs[i]; var b = rs[j]
			if a.centre().distance_to(b.centre()) > (a.length + b.length) * 0.5 + a.half_width + b.half_width: continue
			var lo := INF; var hi := -INF
			for u in 21: for v in 7:
				var p: Vector3 = a.point(a.length * u / 20.0, a.half_width * (v / 3.0 - 1.0))
				var q: Vector2 = b.to_local(p)
				if b.inside(q):
					var d: float = p.y - b.height(q.x, q.y)
					lo = minf(lo, d); hi = maxf(hi, d)
			if lo == INF: continue
			if lo < 0.0 and hi > 0.0: crossing += 1
			if lo < GAP and hi > -GAP:
				bad += 1
				if examples.size() < 6: examples.append([a.kind, b.kind, snappedf(lo, 0.1), snappedf(hi, 0.1), a.centre().round(), b.centre().round(), a.id, b.id, a.length, b.length, load("res://world/gen.gd").conflict(a, b), load("res://world/gen.gd").near(a, b), a.half_width, a.origin, load("res://world/gen.gd").road.size()])
	print("RAMPS %d  too close %d  crossing %d  (%.1f%% of ramps)" % [total, bad, crossing, 200.0 * bad / maxf(total, 1)])
	for e in examples: print("  ", e)
	quit()
