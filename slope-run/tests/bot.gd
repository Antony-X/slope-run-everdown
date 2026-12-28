extends Node
## Can the course always be passed? Rides many courses with two keys at 60 or 240 steps a second and reports every death.
## godot --headless --path . res://tests/bot.tscn -- runs=20 parts=120 seed=1
var runs := 12
var parts := 120
var first := 1
var fps := 120.0
var deaths := {}
var total := 0
var time := 0.0
var close := 0
var land := 0
var main: Node
var only := ""
var again := false         ## let go of the keys now and then, crash, continue, and see if the next 4 seconds can be survived
var cont := [0, 0]


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		var kv := a.split("=")
		if kv[0] == "runs": runs = int(kv[1])
		if kv[0] == "parts": parts = int(kv[1])
		if kv[0] == "seed": first = int(kv[1])
		if kv[0] == "fps": fps = float(kv[1])
		if kv[0] == "revive": again = true
		if kv[0] == "keys": load("res://tests/bot_controls.gd").keys = true
		if kv[0] == "over": load("res://tests/bot_controls.gd").over = true
		if kv[0] == "only": only = kv[1]
		if kv[0] == "lag": load("res://tests/bot_controls.gd").lag = float(kv[1])
	Game.world_seed = first
	main = load("res://main.tscn").instantiate()
	add_child(main)
	main.set_process(false)
	main.parts.controls.set_script(load("res://tests/bot_controls.gd"))
	Game.world.only = only
	Game.near_miss.connect(func(_c, _p): close += 1)
	Game.landed.connect(func(_q, _s, _p, _n, _a): land += 1)
	var top := 0.0
	var t0 := Time.get_ticks_msec()
	for i in runs:
		if Time.get_ticks_msec() - t0 > 33000:
			print("  time is up after %d runs" % i)
			break
		Game.world_seed = first + i
		main.restart()
		while again and Game.count < parts and Time.get_ticks_msec() - t0 < 33000: _crash_and_continue()
		while not Game.dead and Game.count < parts and Time.get_ticks_msec() - t0 < 38000:
			main._process(1.0 / fps)
			time += 1.0 / fps
			top = maxf(top, Game.speed())
		total += Game.count
		if Game.dead:
			var w: Node = Game.world
			var kind := "?"
			var id := 0
			for r: Ramp in w.ramps:
				if r.origin.z > Game.ball.pos.z: id = r.piece
			kind = w.names.get(id, "?")
			deaths[kind] = deaths.get(kind, 0) + 1
			print("  seed %d died at part %d (%s, stage %d) %s  way off %.1f  speed %.0f  x speed %.0f" % [first + i, Game.count, kind, w.safe.stage, "broke" if main.parts.shards.broken else "fell",
				(w.ways[0].x if w.ways.size() else 0.0) - Game.ball.pos.x, Game.speed(), Game.ball.vel.x])
	print("BOT %d runs, %d parts passed, %d deaths %s  %.0f s played  close calls %d  landings %d  top speed %.0f km/h  parts per second %.2f" % [runs, total, deaths.values().reduce(func(a, b): return a + b, 0), deaths, time, close, land, top * 3.6, total / time])
	if again: print("CONTINUED %d times, died within 4 s: %d" % cont)
	get_tree().quit()


func _crash_and_continue() -> void:
	var c: Node = main.parts.controls
	var t := randf_range(1.0, 6.0)
	while t > 0.0 and not Game.dead:
		main._process(1.0 / fps)
		t -= 1.0 / fps
	c.off = [-1.0, 0.0, 1.0].pick_random()
	while not Game.dead: main._process(1.0 / fps)
	c.off = null
	for i in int(fps * randf_range(0.3, 2.5)): main._process(1.0 / fps)      # looks at the result, the ball keeps falling
	var kind: String = Game.world.names.get(Game.world.safe.piece, "start")
	main.revive()
	cont[0] += 1
	t = 4.0
	while t > 0.0 and not Game.dead:
		main._process(1.0 / fps)
		t -= 1.0 / fps
	if Game.dead:
		cont[1] += 1
		print("  no way on after continue at part %d (%s)" % [Game.count, kind])
		main.restart()
