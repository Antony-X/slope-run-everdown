extends Node
## Chain, tier, heat, score and records. The only writer of Game.chain, tier, heat and score.
const STEPS: Array[int] = [0, 3, 7, 13, 21, 32]     ## chain needed for each tier
const COOL_AFTER := 9.0                             ## seconds without a good move before the chain cools
const COOL_EVERY := 2.5
const MIN_AIR := 0.35                               ## shorter hops are not landings
const KEYS: Array[String] = ["top_speed", "depth", "distance", "line", "air", "chain", "silks", "smashed", "threaded", "score"]
const TITLES := {"top_speed": "Top speed", "depth": "Depth", "distance": "Distance", "air": "Longest flight",
	"line": "Longest line", "chain": "Best chain", "silks": "Silk landings", "smashed": "Walls broken", "threaded": "Gaps threaded", "score": "Score"}

var run := {}                ## this run: KEYS plus "time" and "splits" (seconds to reach each 1000 m)
var best := {}               ## the records, same shape
var line := 0.0              ## metres ridden since the last rough landing
var best_line := 0.0         ## the longest line ever
var smashed := 0             ## glass walls broken and gaps threaded in this run
var threaded := 0
var multiplier := 1          ## what landings are worth right now, tier + 1
var _idle := 0.0
var _announced := {}
var _target := {}            ## the records as they were when this run started
var _base := 0.0             ## Game.depth() at the start of the run
var _task := -1
var _dirty := false
var _check := 0.0
var _file := "user://records.json"


## Tests must never touch the player's records.
static func save_dir() -> String:
	if OS.get_cmdline_user_args().is_empty() and DisplayServer.get_name() != "headless":
		return "user://"
	DirAccess.make_dir_recursive_absolute("user://test")
	return "user://test/"


func _ready() -> void:
	_file = save_dir() + "records.json"
	best = _blank()
	_load()
	run = _blank()
	_target = best.duplicate(true)
	Game.landed.connect(_on_landed)
	Game.released.connect(_on_released)
	Game.near_miss.connect(_on_near_miss)
	Game.smashed.connect(_on_smashed)
	Game.threaded.connect(_on_threaded)
	Game.run_started.connect(_on_run_started)


func _blank() -> Dictionary:
	var d := {"time": 0.0, "splits": []}
	for k in KEYS: d[k] = 0.0
	return d


func _on_run_started() -> void:
	_keep_records()
	run = _blank()
	_target = best.duplicate(true)
	_announced.clear()
	_idle = 0.0
	line = 0.0
	smashed = 0
	threaded = 0
	Game.chain = 0
	Game.tier = 0
	Game.heat = 0.0
	Game.score = 0.0
	multiplier = 1
	_base = Game.depth()
	if _base < 200.0: _base = 0.0
	_save()


func tick(dt: float, _real_dt: float) -> void:
	if _task != -1 and WorkerThreadPool.is_task_completed(_task):
		WorkerThreadPool.wait_for_task_completion(_task)
		_task = -1
	if dt <= 0.0: return
	var sp: float = Game.speed()
	var depth: float = Game.depth() - _base
	run.time += dt
	run.distance += sp * dt
	line += sp * dt
	run.line = maxf(run.line, line)
	best_line = maxf(best.line, run.line)
	run.top_speed = maxf(run.top_speed, sp)
	if depth > run.depth:
		Game.score += (depth - run.depth) * (1.0 + 0.25 * Game.heat)
		run.depth = depth
	run.score = Game.score
	_split(depth)
	_cool(dt)
	Game.heat += (float(Game.tier) - Game.heat) * (1.0 - exp(-dt * (2.6 if Game.tier > Game.heat else 1.5)))
	_check -= dt
	if _check <= 0.0:
		_check = 0.25
		for k in KEYS: _record(k)


func _split(depth: float) -> void:
	var splits: Array = run.splits
	if depth < 1000.0 * (splits.size() + 1): return
	splits.append(run.time)
	var i := splits.size() - 1
	var old: Array = _target.splits
	if i < old.size() and run.time < old[i] - 0.05:
		Game.record_beaten.emit("%d m" % ((i + 1) * 1000), run.time)
	_keep_records()
	_save()


## Emitted once per record and run, and only when there was a record to beat.
func _record(k: String) -> void:
	if _announced.has(k) or _target[k] <= 0.0 or run[k] <= _target[k]: return
	_announced[k] = true
	if k != "distance": Game.record_beaten.emit(TITLES[k], run[k])


func _on_landed(quality: float, _speed: float, _pos: Vector3, _normal: Vector3, air: float) -> void:
	if air < MIN_AIR: return
	run.air = maxf(run.air, air)
	if quality <= 0.6: line = 0.0
	if quality > 0.9:
		run.silks += 1.0
		Game.score += 150.0 * multiplier
		_gain(2)
	elif quality > 0.6:
		Game.score += 60.0 * multiplier
		_gain(1)
	else:
		_drop()


func _on_released(power: float) -> void:
	if power < 0.75: return
	Game.score += 80.0 * power * multiplier
	_gain(1)


func _on_near_miss(closeness: float, _pos: Vector3) -> void:
	Game.score += 50.0 * closeness * multiplier
	_idle = minf(_idle, COOL_AFTER * 0.5)


func _on_smashed(_pos: Vector3, _speed: float, clean: bool) -> void:
	smashed += 1
	run.smashed = float(smashed)
	Game.score += (100.0 if clean else 60.0) * multiplier
	_gain(1)


func _on_threaded(_pos: Vector3, tightness: float) -> void:
	threaded += 1
	run.threaded = float(threaded)
	Game.score += (100.0 + 150.0 * tightness) * multiplier
	_gain(2)


func _gain(n: int) -> void:
	_idle = 0.0
	Game.chain += n
	run.chain = maxf(run.chain, Game.chain)
	_set_tier()


## A rough landing costs one tier, never all of them.
func _drop() -> void:
	_idle = 0.0
	var old: int = Game.tier
	var new_tier := maxi(old - 1, mini(old, 1))
	Game.chain = STEPS[new_tier]
	Game.tier = new_tier
	multiplier = new_tier + 1
	if new_tier < old: Game.chain_dropped.emit(old, new_tier)
	Game.chain_changed.emit(Game.chain, new_tier)


## Cruising without doing anything lets the chain fade slowly, down to tier 1.
func _cool(dt: float) -> void:
	_idle += dt
	if _idle < COOL_AFTER: return
	_idle -= COOL_EVERY
	if Game.chain > STEPS[1]:
		Game.chain -= 1
		_set_tier()


func _set_tier() -> void:
	var t := 0
	while t < STEPS.size() - 1 and Game.chain >= STEPS[t + 1]: t += 1
	Game.tier = t
	multiplier = t + 1
	Game.chain_changed.emit(Game.chain, t)


func _keep_records() -> void:
	for k in KEYS:
		if run[k] > best[k]:
			best[k] = run[k]
			_dirty = true
	for i in run.splits.size():
		if i >= best.splits.size():
			best.splits.append(run.splits[i])
			_dirty = true
		elif run.splits[i] < best.splits[i]:
			best.splits[i] = run.splits[i]
			_dirty = true


func _load() -> void:
	if not FileAccess.file_exists(_file): return
	var j := JSON.new()
	if j.parse(FileAccess.get_file_as_string(_file)) != OK or not j.data is Dictionary: return
	for k in KEYS:
		if j.data.get(k) is float: best[k] = j.data[k]
	if j.data.get("splits") is Array:
		for x in j.data.splits:
			if x is float: best.splits.append(x)


func _save() -> void:
	if not _dirty or _task != -1: return
	_dirty = false
	_task = WorkerThreadPool.add_task(_write.bind(_file, JSON.stringify(best)))


static func _write(file: String, text: String) -> void:
	var f := FileAccess.open(file + ".tmp", FileAccess.WRITE)
	if f == null: return
	f.store_string(text)
	f.close()
	DirAccess.rename_absolute(file + ".tmp", file)


func _exit_tree() -> void:
	if _task != -1: WorkerThreadPool.wait_for_task_completion(_task)
	_task = -1
	_keep_records()
	if _dirty: _write(_file, JSON.stringify(best))
