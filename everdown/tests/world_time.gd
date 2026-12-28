extends SceneTree
func _initialize() -> void:
	await process_frame
	var w = load("res://world/world.gd").new()
	w._lay_road()
	var G = load("res://world/gen.gd")
	print("road ", G.road.size(), " cell ", G.road_cell, " end ", G.road_end, " heading ", G.road_heading)
	for f in G.road: print(f.origin, " ", f.centre(), " ", f.length)
	var C = load("res://world/chunk.gd")
	for kk in 125:
		var k := Vector3i(kk % 5 - 2, (kk / 5) % 5 - 3, kk / 25 - 2)
		var c = C.new(k)
		c.generate()
		for r in c.ramps:
			for f in G.road:
				var q = r.origin
				r.origin += Vector3(c.base)
				if G.conflict(r, f): print("  CONFLICT ", r.id, " near ", G.near(r, f), " c ", r.centre(), " ", k, " L ", r.length, " base ", c.base)
				r.origin = q
	quit()
