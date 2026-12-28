extends Node
## Headless race: godot --headless --fixed-fps 120 --path . res://tests/compete_race.tscn -- secs=180 heat=2
## Prints places, gaps, passes and the cost of rivals and score per frame. heat=-1 leaves the tier to score.gd.
var secs := 120.0
var heat := -1.0
var restart_at := 0.0
var t := 0.0
var main: Node
var passes := 0
var places := [0, 0, 0, 0, 0, 0, 0]
var worst := 0.0
var respawns := 0
var ground := 0
var frames := 0
var pg := 0
var us_r := PackedFloat32Array()
var us_s := PackedFloat32Array()
var last := []
var next := 10.0

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		var kv := a.split("=")
		if kv[0] == "secs": secs = float(kv[1])
		if kv[0] == "heat": heat = float(kv[1])
		if kv[0] == "restart": restart_at = float(kv[1])
	Game.rival_passed.connect(func(_n, _w): passes += 1)
	Game.record_beaten.connect(func(w, v): print("  record %s %.1f" % [w, v]))
	main = load("res://main.tscn").instantiate()
	add_child(main)
	main.set_process(false)
	if main.parts.has("controls"): main.parts.controls.set_script(load("res://tests/bot_controls.gd"))
	last.resize(5)
	last.fill(Vector3.ZERO)

func _process(_d: float) -> void:
	var dt := 1.0 / 120.0
	t += dt
	main.parts.controls.tick(dt)
	Game.time += dt
	Game.world.update(dt)
	main._simulate(dt)
	var a := Time.get_ticks_usec()
	main.parts.score.tick(dt, dt)
	if heat >= 0.0: Game.heat = heat
	var b := Time.get_ticks_usec()
	main.parts.rivals.tick(dt, dt)
	var c := Time.get_ticks_usec()
	us_s.append(b - a)
	us_r.append(c - b)
	var r = main.parts.rivals
	places[r.place] += 1
	frames += 1
	if Game.ball.grounded: pg += 1
	if OS.get_cmdline_user_args().has("v") and frames % 60 == 0:
		var x = r._r[0]
		print("   v %.0f,%.0f,%.0f ramp=%s target=%s left=%.1f lead=%.1f dist=%.0f near=%d" % [x.vel.x, x.vel.y, x.vel.z, x.ramp != null, x.target != null, x.left, x.lead, x.pos.distance_to(Game.ball.pos), Game.world.ramps_near(x.pos + x.vel).size()])
	for i in 5:
		worst = maxf(worst, absf(r.list[i].gap))
		if r._r[i].show < 0.01 and t > 1.0: respawns += 1
		if r._r[i].ramp: ground += 1
		if not r.list[i].pos.is_finite(): print("BAD POSITION ", i)
	if t > next:
		next += 10.0
		var g := []
		for i in 5: g.append(int(r.list[i].gap))
		print("t=%.0f depth=%.0f speed=%.0f tier=%d heat=%.1f chain=%d place=%d gaps=%s ghost=%s %.0f" % [t, Game.depth(), Game.speed(), Game.tier, Game.heat, Game.chain, r.place, g, r.ghost.active, r.ghost.gap])
	if restart_at > 0.0 and t > restart_at:
		restart_at = 0.0
		print("restart")
		main.restart()
	if t > secs:
		us_r.sort(); us_s.sort()
		print("passes=%d places(1..6)=%s worst gap=%.0f respawn frames=%d grounded share=%.2f" % [passes, places.slice(1), worst, respawns, float(ground) / frames / 5.0])
		print("rivals us: median %.0f p99 %.0f max %.0f   score us: median %.0f p99 %.0f" % [us_r[frames / 2], us_r[int(frames * 0.99)], us_r[-1], us_s[frames / 2], us_s[int(frames * 0.99)]])
		if "stat" in r._r[0]: for i in 5: print("landed, left at end, side, start, height, no landing found: ", r._r[i].stat)
		print("player grounded share %.2f" % (float(pg) / frames))
		print("run ", main.parts.score.run)
		get_tree().quit()
