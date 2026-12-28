extends Node
## The real main loop with a bot, no window: does a rescue ramp ever cross another ramp, how long are the falls, what does the ball land on?
## godot --headless --path . res://tests/live.tscn -- secs=60 bot=expert seed=1
const DT := 1.0 / 240.0
var secs := 60.0
var t := 0.0
var main: Node
var air := 0.0
var airs := PackedFloat32Array()
var kinds := {}
var seen := {}
var catches := 0
var cross := 0
var close := 0
var ground := 0.0            ## seconds spent rolling
var worst_loss := 0.0        ## biggest share of speed lost within half a second
var losses := 0              ## times more than a quarter of the speed went within half a second
var past := PackedFloat32Array()
var wait := 0.0
var examples := []
var quality := {"silk": 0, "clean": 0, "rough": 0}

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		var kv := a.split("=")
		if kv[0] == "secs": secs = float(kv[1])
		if kv[0] == "seed": Game.world_seed += int(kv[1])
	main = load("res://main.tscn").instantiate()
	add_child(main)
	main.set_process(false)
	main.parts.controls.set_script(load("res://tests/bot_controls.gd"))
	Game.landed.connect(func(q, _s, _p, _n, a):
		if a < 0.35: return
		airs.append(a)
		var k: float = Game.ball.ramp.kind if Game.ball.ramp else -1.0
		kinds[k] = kinds.get(k, 0) + 1
		quality["silk" if q > 0.9 else ("clean" if q > 0.6 else "rough")] += 1)

func _process(_d: float) -> void:
	for i in 4: _step()          # four steps a frame, so the loading threads get about the time they have in play
	if t > secs: _report()

func _step() -> void:
	t += DT
	main._process(DT)
	if Game.ball.grounded: ground += DT
	past.append(Game.speed())
	if past.size() > 120:
		var lost := 1.0 - Game.speed() / maxf(past[past.size() - 121], 1.0)
		worst_loss = maxf(worst_loss, lost)
		wait -= DT
		if lost > 0.25 and wait <= 0.0:
			losses += 1
			wait = 2.0
	for r: Ramp in Game.world._extra:
		if r.kind != 2.0 or seen.has(r): continue
		seen[r] = true
		catches += 1
		for o: Ramp in Game.world.ramps_within(r.centre(), 420.0):
			if o == r: continue
			var g := _gap(r, o)
			if g.x == INF: continue
			if g.x < 0.0 and g.y > 0.0: cross += 1
			if g.x < 5.0 and g.y > -5.0:
				close += 1
				if examples.size() < 5: examples.append([r.kind, o.kind, snappedf(g.x, 0.1), snappedf(g.y, 0.1)])

static func _gap(a: Ramp, b: Ramp) -> Vector2:
	var out := Vector2(INF, -INF)
	if a.centre().distance_to(b.centre()) > (a.length + b.length) * 0.5 + a.half_width + b.half_width: return out
	for u in 21: for v in 7:
		var p := a.point(a.length * u / 20.0, a.half_width * (v / 3.0 - 1.0))
		var q := b.to_local(p)
		if b.inside(q):
			var d := p.y - b.height(q.x, q.y)
			out = Vector2(minf(out.x, d), maxf(out.y, d))
	return out

func _report() -> void:
	airs.sort()
	var n := airs.size()
	print("LIVE %.0fs  rescue ramps %d  crossing %d  too close %d  landings %d by kind %s  %s" % [secs, catches, cross, close, n, kinds, quality])
	if n: print("AIR median %.2f  p90 %.2f  max %.2f   depth %.0f  tier %d  place %d" % [airs[n / 2], airs[int(n * 0.9)], airs[-1], Game.depth(), Game.tier, main.parts.rivals.place])
	print("ROLLING %.0f%% of the time   biggest speed loss in half a second %.0f%%   losses over 25%%: %d" % [100.0 * ground / secs, 100.0 * worst_loss, losses])
	for e in examples: print("  ", e)
	get_tree().quit()
