extends Node
## A player who steers in any direction, also back up the river. Does the ball climb, and does it ever come up through a ramp?
## godot --headless --path . res://tests/upstream.tscn -- secs=45 bot=roam|back|circle seed=1
const DT := 1.0 / 240.0
var secs := 45.0
var mode := "roam"
var t := 0.0
var main: Node
var rng := RandomNumberGenerator.new()
var want := 0.0
var next := 0.0
var climbed := 0.0           ## metres gained upwards in all
var up_time := 0.0           ## seconds spent rising faster than 3 m/s
var longest_up := 0.0        ## biggest climb without a break
var rise := 0.0
var through := 0             ## times the ball came up through a ramp from below
var through_rescue := 0
var under := {}              ## ramp -> the ball is below its surface right now
var rescues := 0
var rescue_above := 0        ## rescue ramps that stood up over the ball or over its way to them
var landings := 0
var on_rescue := 0
var speeds := PackedFloat32Array()
var examples := []
var climbs := []
var why := ""


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		var kv := a.split("=")
		if kv[0] == "secs": secs = float(kv[1])
		if kv[0] == "seed": Game.world_seed += int(kv[1]); rng.seed = int(kv[1])
		if kv[0] == "bot": mode = kv[1]
	main = load("res://main.tscn").instantiate()
	add_child(main)
	main.set_process(false)
	main.parts.controls.set_script(load("res://tests/bot_controls.gd"))
	main.parts.controls.mode = "none"
	Game.catch_ramp.connect(_on_rescue)
	Game.landed.connect(func(_q, _s, _p, _n, a):
		if a < 0.35: return
		landings += 1
		if Game.ball.ramp and Game.ball.ramp.kind == 2.0: on_rescue += 1)


func _process(_d: float) -> void:
	for i in 4: _step()
	if t > secs: _report()


func _steer() -> void:
	var b: BallSim = Game.ball
	var now := atan2(b.vel.x, -b.vel.z)
	if t > next:
		next = t + rng.randf_range(1.5, 4.0)
		want = rng.randf_range(-PI, PI)
	var flow: float = Game.world.Gen.flow(b.pos.x + Game.off_x, b.pos.y + Game.off_y, b.pos.z + Game.off_z)
	if mode == "back": want = flow + PI
	if mode == "circle": Game.steer = 0.8
	else: Game.steer = clampf(angle_difference(now, want) * 3.0, -1.0, 1.0)
	Game.heavy = fmod(t, 5.0) > 4.2


func _step() -> void:
	t += DT
	var before: Vector3 = Game.ball.pos
	var o0 := Game.off_y
	_steer()
	main._process(DT)
	var b: BallSim = Game.ball
	var up := b.pos.y + Game.off_y - before.y - o0
	if up > 0.0:
		climbed += up
		rise += up
		longest_up = maxf(longest_up, rise)
	else:
		if rise > 15.0: climbs.append("climb %.0f m until %.1fs: %s" % [rise, t, why])
		rise = 0.0
		why = ""
	if up > 0.0 and int(t * 240.0) % 60 == 0:
		var f := atan2(b.vel.x, -b.vel.z)
		var fl := atan2(b.stream.x, -b.stream.z)
		if b.grounded:
			var d := b.ramp.dir_flat(b.sl.x)
			why += " [ground kind %.0f k %.2f s %.0f/%.0f lat %.0f off ramp %.0f off river %.0f sp %.0f]" % [b.ramp.kind, b.ramp.k, b.sl.x, b.ramp.length, b.sl.y, rad_to_deg(angle_difference(atan2(d.x, -d.z), f)), rad_to_deg(angle_difference(fl, f)), b.vel.length()]
		else: why += " [air vy %.0f off river %.0f]" % [b.vel.y, rad_to_deg(angle_difference(fl, f))]
	if b.vel.y > 3.0: up_time += DT
	speeds.append(b.vel.length())
	for r: Ramp in Game.world.ramps_near(b.pos):
		var q := r.to_local(b.pos)
		if not r.inside(q, -0.5):
			under.erase(r)
			continue
		var gap := b.pos.y - r.height(q.x, q.y)
		if gap < -0.2: under[r] = true
		elif gap > 0.2 and under.has(r):
			under.erase(r)
			through += 1
			if r.kind == 2.0: through_rescue += 1
			if examples.size() < 4: examples.append("%.1fs kind %.0f vy %.0f" % [t, r.kind, b.vel.y])


func _on_rescue(r: Ramp) -> void:
	rescues += 1
	for p: Vector3 in Game.world.path:
		var q := r.to_local(p)
		if not r.inside(q): continue
		if p.y < r.height(q.x, q.y) - 0.5:
			rescue_above += 1
		return


func _report() -> void:
	speeds.sort()
	print("UPSTREAM %s %.0fs: depth %.0f  climbed %.0f m (longest %.0f)  rising %.0f%%  up through ramps %d (rescue %d)  rescues %d, met from below %d  landings %d, on rescue %d  speed median %.0f top %.0f m/s" % [
		mode, secs, Game.depth(), climbed, longest_up, 100.0 * up_time / secs, through, through_rescue, rescues, rescue_above, landings, on_rescue, speeds[speeds.size() / 2], speeds[-1]])
	for e in examples + climbs: print("  ", e)
	get_tree().quit()
