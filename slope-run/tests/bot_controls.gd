extends Node
## Plays like a person: sees the course ahead and presses left or right. bot=good | idle
static var lag := 0.0            ## seconds until it reacts to the next obstacle, after the last one
static var keys := false         ## only fully left, nothing or fully right
static var over := false         ## rides over the tunnels
var off = null                   ## hold this instead of playing


func tick(_real_dt: float) -> void:
	Game.time_scale = 1.0
	Game.slowmo = false
	Game.steer = off if off != null else 0.0 if "bot=idle" in OS.get_cmdline_user_args() else steer(Game.ball, Game.world)


static func steer(b: BallSim, w: Node) -> float:
	var way = null
	var before := INF                           # when the last point was passed, in metres
	for k in w.ways:
		if k.z < b.pos.z:
			way = k
			break
		before = k.z - b.pos.z
	if way == null or before < lag * -b.vel.z: return 0.0
	var f := maxf(-b.vel.z, 1.0)
	var soon: float = maxf(f, (f + b.ramp.v0) * 0.5) if b.ramp != null else f        # after a continue the ball is still getting faster
	var x: float = way.over if over and not is_nan(way.over) else way.x
	if way.block != null:                       # a moving block: go to the side that will be free when we get there
		var there: float = way.block.x_at(Game.time + (b.pos.z - way.block.pos.z) / soon)
		x = way.block.home.x + (6.9 if there < way.block.home.x else -6.9)
	if not way.trio.is_empty():                 # the lowest of three
		var low := 9.0
		for k in way.trio:
			var up: float = k.up_at(Game.time + (b.pos.z - k.home.z) / soon) + absf(k.home.x - b.pos.x) * 0.004
			if up < low:
				low = up
				x = k.home.x
	var most := BallSim.SIDE * (1.0 + f / 250.0)
	var hold: float = b._tilt.y * BallSim.TILT / most if b.grounded else 0.0
	var rest := x - b.pos.x - b.vel.x / (BallSim.GRIP if b.grounded else BallSim.AIR_GRIP)       # how far off it would come to rest
	if keys: return 0.0 if absf(rest) < 0.5 and absf(hold) < 0.3 else signf(rest + hold * 2.0)
	return clampf(rest * 8.0 / most + hold, -1.0, 1.0)
