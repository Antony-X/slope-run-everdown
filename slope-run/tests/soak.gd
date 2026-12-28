extends Node
## Lag detector: plays for `secs` and reports frame times, every slow frame, and the cost of each part.
## bash tests/soak.sh 60 expert
var secs := 60.0
var last := 0
var t := 0.0
var ft := PackedFloat32Array()
var slow := PackedStringArray()
var main: Node
var speeds := PackedFloat32Array()
var air := 0.0
var worst_air := 0.0
var stuck := 0.0
var lands := {"silk": 0, "clean": 0, "rough": 0}
func _ready() -> void:
	get_window().unfocusable = true
	DisplayServer.window_set_position(Vector2i(-6000, 0))       # never on the player's screen
	print("window mode %d at %s size %s" % [DisplayServer.window_get_mode(), DisplayServer.window_get_position(), DisplayServer.window_get_size()])
	for a in OS.get_cmdline_user_args():
		if a.begins_with("secs="): secs = float(a.trim_prefix("secs="))
	Game.world_seed = 5
	main = load("res://main.tscn").instantiate()
	add_child(main)
	if main.parts.has("controls"): main.parts.controls.set_script(load("res://tests/bot_controls.gd"))
	Game.landed.connect(func(q, _s, _p, _n, _a): lands["silk" if q > 0.9 else "clean" if q > 0.6 else "rough"] += 1)
func _process(_smoothed: float) -> void:
	var now := Time.get_ticks_usec()   # the engine's own delta is smoothed and hides hitches
	var dt := (now - last) / 1000000.0 if last else 0.0
	last = now
	t += dt
	Game.paused = false
	if t < 3.0: return
	main.profiling = true
	ft.append(dt * 1000.0)
	speeds.append(Game.speed())
	air = 0.0 if Game.ball.grounded else air + dt
	worst_air = maxf(worst_air, air)
	if Game.speed() < 12.0: stuck += dt
	if dt > 0.0045 and slow.size() < 25: slow.append("%.1fs %.1fms" % [t, dt * 1000.0])
	if t < secs + 3.0: return
	var a := ft.duplicate(); a.sort()
	var sp := speeds.duplicate(); sp.sort()
	print("FRAMES %d  median %.2f  p99 %.2f  p99.9 %.2f  max %.2f ms  over 4.5ms: %d" % [a.size(), a[a.size() / 2], a[int(a.size() * 0.99)], a[int(a.size() * 0.999)], a[-1], Array(a).filter(func(x): return x > 4.5).size()])
	print("SLOW ", ", ".join(slow))
	print("GPU ms ", snappedf(RenderingServer.viewport_get_measured_render_time_gpu(get_viewport().get_viewport_rid()), 0.01), "  draw calls ", RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME), "  tris ", RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME))
	for n in main.prof: print("PART %-10s avg %.3f ms  worst %.2f ms" % [n, main.prof[n][0] / 1000.0 / ft.size(), main.prof[n][1] / 1000.0])
	print("PLAY speed p10 %.0f median %.0f p90 %.0f max %.0f  worst air %.1fs  slow time %.1fs  count %d  %s" % [sp[sp.size() / 10], sp[sp.size() / 2], sp[sp.size() * 9 / 10], sp[-1], worst_air, stuck, Game.count, lands])
	get_tree().quit()
func _enter_tree() -> void:
	RenderingServer.viewport_set_measure_render_time(get_viewport().get_viewport_rid(), true)
