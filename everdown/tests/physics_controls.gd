extends Node
## Feeds fake mouse and key input through the real controls and measures how fast the ball answers.
func _ready() -> void:
	var c: Node = load("res://core/controls.gd").new()
	add_child(c)
	for sp in [40.0, 90.0, 140.0]:
		for fps in [60, 360]:
			var b := BallSim.new(); Game.ball = b
			b.vel = Vector3(0, 0, -sp); b.pos = Vector3(0, 100, 0)
			c.tick(1.0 / fps)
			var m := InputEventMouseMotion.new(); m.relative = Vector2(60, 0)
			c._input(m)
			var t := 0.0; var t90 := 0.0; var goal := 60 * 0.0021; var first := 0.0
			while t < 0.4:
				c.tick(1.0 / fps)
				b.vel.y = 0.0
				b.step(1.0 / fps, Game.steer, false, 0.0, [])
				t += 1.0 / fps
				var a := atan2(b.vel.x, -b.vel.z)
				if first == 0.0: first = a
				if t90 == 0.0 and a > goal * 0.9: t90 = t
			print("mouse 60 px at %d m/s, %d fps: asked %.3f rad, turned %.3f, first frame %.4f, 90%% after %.0f ms" % [sp, fps, goal, atan2(b.vel.x, -b.vel.z), first, t90 * 1000])
	var k := InputEventKey.new(); k.physical_keycode = KEY_D; k.pressed = true
	Input.parse_input_event(k); Input.flush_buffered_events()
	for i in 18:
		c.tick(1.0 / 360.0)
		if i % 4 == 1: print("key D after %.1f ms: steer %.2f" % [(i + 1) / 0.36, Game.steer])
	# Space right after a pause changes nothing for 0.15 s, and a ball loaded before the pause stays loaded.
	var space := InputEventKey.new(); space.physical_keycode = KEY_SPACE; space.pressed = true
	for before in [false, true]:
		space.pressed = before; Input.parse_input_event(space); Input.flush_buffered_events()
		for i in 100: c.tick(0.01)
		Game.paused = true; c.tick(0.01)
		space.pressed = not before; Input.parse_input_event(space); Input.flush_buffered_events()
		Game.paused = false
		var kept := 0.0
		while Game.heavy == before and kept < 1.0: c.tick(0.005); kept += 0.005
		print("%s space held %s before the pause: state kept for %.3f s" % ["ok  " if kept > 0.14 and kept < 0.17 else "FAIL", before, kept])
	get_tree().quit()
