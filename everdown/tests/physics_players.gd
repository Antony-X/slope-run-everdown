extends Node
## Players that differ only in how they use Space, in the real world generator, with heat rising from their own landings.
## godot --headless --path . res://tests/physics_players.tscn -- secs=60 modes=timed,random heats=-1,5 seeds=1,2 [show]
## heat -1 means it rises from the player's own landings
const Bot := preload("res://tests/bot_controls.gd")
const STEPS := [0, 3, 7, 13, 21, 32]
var show := false
var secs := 60.0
var modes := PackedStringArray(["idle", "never", "always", "random", "timed"])
var heats := PackedFloat64Array([-1.0, 5.0])
var seeds := PackedFloat64Array([20261228, 7, 99])

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a == "show": show = true
		if a.begins_with("secs="): secs = float(a.trim_prefix("secs="))
		if a.begins_with("modes="): modes = a.trim_prefix("modes=").split(",")
		if a.begins_with("heats="): heats = a.trim_prefix("heats=").split_floats(",")
		if a.begins_with("seeds="): seeds = a.trim_prefix("seeds=").split_floats(",")
	for fixed: float in heats:
		print("heat from play" if fixed < 0.0 else "heat fixed at %.0f" % fixed)
		for mode: String in modes: await play(mode, fixed)
	get_tree().quit()

func play(mode: String, fixed: float) -> void:
	var speeds := PackedFloat32Array(); var lands := 0; var silk := 0; var rough := 0; var early := []; var t80 := 0; var starts := 0
	var log_ := []; var fell := 0.0; var low := []; var silk_slow := 0; var n_slow := 0; var tiers := 0.0
	for seed_f in seeds:
		var seed_ := int(seed_f)
		Game.world_seed = seed_
		var w: Node = load("res://world/world.gd").new()
		Game.world = w; Game.off_x = 0; Game.off_y = 0; Game.off_z = 0
		var b := BallSim.new(); Game.ball = b
		add_child(w)
		var s: Dictionary = w.start(); b.pos = s.pos; b.vel = s.vel
		var rng := RandomNumberGenerator.new(); rng.seed = seed_
		var t := 0.0; var chain := 0; var heat := maxf(fixed, 0.0); var tier := 0; var hold := false; var flip := 0.5; var got80 := -1.0
		starts += 1
		var at := [0, 0, 0]
		while t < secs:
			Game.time = t; Game.steer = 0.0; Game.heat = heat; Game.heavy = hold
			w.update(1.0 / 120.0)
			var near: Array = w.ramps_near(b.pos)
			var o := Bot.expert(b, near) if mode != "idle" else Vector2.ZERO
			match mode:
				"always": hold = true
				"random":
					if t > flip: hold = not hold; flip = t + rng.randf_range(0.2, 1.6)
				"timed": hold = o.y > 0.5
				_: hold = false
			Game.steer = o.x
			for i in 2:
				var v := b.vel
				b.step(1.0 / 240.0, o.x, hold, heat, near)
				if b.ev_landed:
					lands += 1; silk += int(b.ev_quality > 0.9); rough += int(b.ev_quality <= 0.6)
					if v.length() < 85.0: n_slow += 1; silk_slow += int(b.ev_quality > 0.9)
					if b.ev_quality > 0.6: chain += 2 if b.ev_quality > 0.9 else 1
					else: chain = STEPS[maxi(tier - 1, mini(tier, 1))]
					tier = 0
					for j in 6: if chain >= STEPS[j]: tier = j
					var fl := Vector2(v.x, v.z); var df := b.ramp.dir_flat(b.sl.x)
					log_.append("%.0f:%.1f/%.0f/%.1f/%.0f" % [b.ramp.kind, rad_to_deg(asin(b.steep)), v.length(), b.ev_air, rad_to_deg(fl.angle_to(Vector2(df.x, df.z)))])
			if fixed < 0.0: heat += (float(tier) - heat) * (1.0 - exp(-(1.0 / 120.0) * (2.6 if tier > heat else 1.5)))
			tiers += tier / 120.0
			t += 1.0 / 120.0
			var sp := b.vel.length()
			speeds.append(sp)
			if got80 < 0.0 and sp >= 80.0: got80 = t
			for j in 3: if t >= [4.0, 6.0, 8.0][j] and at[j] == 0: at[j] = roundi(sp)
			if b.pos.length_squared() > 1e6:
				var o2 := b.pos.round()
				Game.off_x += int(o2.x); Game.off_y += int(o2.y); Game.off_z += int(o2.z)
				b.shift(o2); Game.origin_shifted.emit(o2)
		early.append("%s 80 at %.1fs" % [at, got80]); fell += Game.depth()
		w.queue_free(); await get_tree().process_frame
	var mean := 0.0
	for x in speeds: mean += x
	mean /= speeds.size()
	speeds.sort()
	print("  %-7s mean %.0f p10 %.0f median %.0f p90 %.0f | tier %.1f | %d landings silk %.0f%% (slow half %d of %d) rough %.0f%% | depth %.0f | speed at 4,6,8 s %s" % [mode, mean, speeds[speeds.size() / 10], speeds[speeds.size() / 2], speeds[speeds.size() * 9 / 10], tiers / (secs * starts), lands, 100.0 * silk / maxi(lands, 1), silk_slow, n_slow, 100.0 * rough / maxi(lands, 1), fell / starts, early])
	if show: print("    kind:angle/speed/air/heading ", " ".join(log_))
