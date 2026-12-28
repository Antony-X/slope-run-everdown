extends Node
## Autopilot + screenshots: godot --path . res://tests/shot.tscn -- out=C:/dir secs=2,5,9 [bot=weave|idle] [size=1600x900]
var out := "user://"
var secs := [2.0, 5.0]
var bot := "weave"
var jump := 0              ## jump=2300 continues that many metres further down, to look at another region
var tag := ""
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

	main = load("res://main.tscn").instantiate()
	add_child(main)
	if main.parts.has("controls"): main.parts.controls.set_script(load("res://tests/bot_controls.gd"))
func _process(dt: float) -> void:
	t += dt
	if jump > 0 and t > 0.5:
		Game.off_y -= jump
		jump = 0
		Game.origin_shifted.emit(Vector3.ZERO)
	var now := Time.get_ticks_usec()
	if last: ft.append((now - last) / 1000.0)
	last = now
	if secs.size() and t >= secs[0]:
		var s = secs.pop_front()
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png("%s/shot_%s%s.png" % [out, tag, str(s)])
		var b: BallSim = Game.ball
		print("t=%.1f speed=%.0f grounded=%s depth=%.0f tier=%d" % [t, Game.speed(), b.grounded, Game.depth(), Game.tier])
		if secs.is_empty():
			var a := ft.slice(ft.size() / 4); a.sort()
			print("frame ms: median %.2f  p99 %.2f  max %.2f  (%d frames)" % [a[a.size() / 2], a[int(a.size() * 0.99)], a[-1], a.size()])
			get_tree().quit()
