extends Node
## Autopilot + screenshots: godot --path . res://tests/shot.tscn -- out=C:/dir secs=2,5,9 [bot=weave|idle] [size=1600x900]
var out := "user://"
var secs := [2.0, 5.0]
var bot := "weave"
var jump := 0              ## jump=2300 continues that many metres further down, to look at another region
var tag := ""
var sd := 5
var only := ""
var seen := false          ## seen=1 hides the steering hint
var acts := {}             ## straight=SEC lets go of the keys, fall=SEC holds right, pause=SEC opens the menu
var t := 0.0
var last := 0
var main: Node
var ft := PackedFloat32Array()
func _ready() -> void:
	get_window().unfocusable = true
	DisplayServer.window_set_position(Vector2i(-6000, 0))       # never on the player's screen
	print("window mode %d at %s size %s" % [DisplayServer.window_get_mode(), DisplayServer.window_get_position(), DisplayServer.window_get_size()])
	for a in OS.get_cmdline_user_args():
		var kv := a.split("=")
		if kv[0] == "out": out = kv[1]
		if kv[0] == "secs": secs = Array(kv[1].split(",")).map(func(x): return float(x))
		if kv[0] == "bot": bot = kv[1]
		if kv[0] == "jump": jump = int(kv[1])
		if kv[0] == "tag": tag = kv[1]
		if kv[0] in ["straight", "fall", "pause"]: acts[kv[0]] = float(kv[1])
		if kv[0] == "seed": sd = int(kv[1])
		if kv[0] == "only": only = kv[1]
		if kv[0] == "over": load("res://tests/bot_controls.gd").over = true
		if kv[0] == "best": Game.best = int(kv[1])
		if kv[0] == "seen": seen = true

	Game.world_seed = sd
	main = load("res://main.tscn").instantiate()
	add_child(main)
	Game.world.only = only
	main.parts.ui._seen = seen
	if only != "": main.restart()
	if main.parts.has("controls"): main.parts.controls.set_script(load("res://tests/bot_controls.gd"))
func _process(dt: float) -> void:
	t += dt
	if jump > 0:                                  # play ahead without drawing, to look at a later stage
		while Game.world.safe.stage < jump and not Game.dead: main._process(1.0 / 120.0)
		jump = 0
	for a: String in acts.keys():
		if t < acts[a]: continue
		acts.erase(a)
		if a == "pause": main.parts.ui.pause(true)
		else: main.parts.controls.off = 1.0 if a == "fall" else 0.0
	var now := Time.get_ticks_usec()
	if last: ft.append((now - last) / 1000.0)
	last = now
	if secs.size() and t >= secs[0]:
		var s = secs.pop_front()
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png("%s/shot_%s%s.png" % [out, tag, str(s)])
		var b: BallSim = Game.ball
		print("t=%.1f speed=%.0f grounded=%s count=%d stage=%d dead=%s" % [t, Game.speed(), b.grounded, Game.count, Game.region, Game.dead])
		if secs.is_empty():
			var a := ft.slice(ft.size() / 4); a.sort()
			print("frame ms: median %.2f  p99 %.2f  max %.2f  (%d frames)" % [a[a.size() / 2], a[int(a.size() * 0.99)], a[-1], a.size()])
			get_tree().quit()
