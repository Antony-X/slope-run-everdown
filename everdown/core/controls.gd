extends Node
## Keyboard, mouse and gamepad -> Game.steer, heavy, slowmo. Also owns the slow-motion time scale.
## Mouse: every pixel is a fixed angle of turn, handed to the ball within about 40 ms, so it stops when the hand stops.
const MOUSE_ANGLE := 0.0021       ## radians of turn for one pixel
const MOUSE_FAST := 38.0          ## 1/s, how quickly the asked angle is delivered
const SLOW := 0.35                ## time scale in slow motion
const SETTLE := 0.15              ## seconds after a pause or a restart in which Space and the left button change nothing

var _owed := 0.0                  ## radians the mouse asked for and the ball has not turned yet
var _key := 0.0
var _ball: BallSim                  ## the ball of this run, to notice a restart
var _silks := 0
var _awake := 0.0                 ## seconds since the last pause or restart


func _input(e: InputEvent) -> void:
	if e is InputEventMouseMotion and not Game.paused:
		_owed += e.relative.x * MOUSE_ANGLE * float(Game.settings.mouse_sens)


func tick(real_dt: float) -> void:
	if Game.paused or Game.ball != _ball:
		_owed = 0.0
		_key = 0.0
	if Game.ball != _ball:
		_ball = Game.ball
		_silks = 0
		_awake = 0.0
		Game.heavy = false
		Game.slow_charge = 1.0
	_awake = 0.0 if Game.paused else _awake + real_dt
	if _ball.silks > _silks:                         # perfect landings give slow motion back
		Game.slow_charge = minf(1.0, Game.slow_charge + 0.12)
		_silks = _ball.silks
	_steer(real_dt)
	var hold := Input.is_physical_key_pressed(KEY_SPACE) or Input.is_physical_key_pressed(KEY_S) \
		or Input.is_physical_key_pressed(KEY_DOWN) or Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT) \
		or Input.is_joy_button_pressed(0, JOY_BUTTON_A)
	if _awake > SETTLE: Game.heavy = hold            # the click that closed the menu is not a jump
	var slow := Input.is_physical_key_pressed(KEY_SHIFT) or Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT) \
		or Input.is_joy_button_pressed(0, JOY_BUTTON_X)
	_slow(slow, real_dt)


func _steer(real_dt: float) -> void:
	var key := float(Input.is_physical_key_pressed(KEY_D) or Input.is_physical_key_pressed(KEY_RIGHT)) \
		- float(Input.is_physical_key_pressed(KEY_A) or Input.is_physical_key_pressed(KEY_LEFT))
	var stick := Input.get_joy_axis(0, JOY_AXIS_LEFT_X)
	if absf(stick) > 0.12: key = clampf(key + stick * absf(stick), -1.0, 1.0)
	if key * _key < 0.0: _key = 0.0                  # changing sides starts at once
	_key = move_toward(_key, key, real_dt * (24.0 if absf(key) > absf(_key) else 30.0))

	var rate := _ball.max_turn() * maxf(Game.time_scale, 0.2)
	_owed = clampf(_owed, -rate * 0.3, rate * 0.3)   # a huge flick must not keep turning for long
	var mouse := clampf(_owed * MOUSE_FAST / rate, -1.0, 1.0)
	_owed -= mouse * rate * real_dt
	Game.steer = clampf(_key + mouse, -1.0, 1.0)


## In fast, out softly. An empty charge must refill a little before it works again.
func _slow(hold: bool, real_dt: float) -> void:
	var on := hold and not Game.paused and Game.slow_charge > (0.0 if Game.slowmo else 0.15)
	Game.slowmo = on
	if not Game.paused:
		Game.slow_charge = clampf(Game.slow_charge + real_dt * (-0.32 if on else 0.1), 0.0, 1.0)
	Game.time_scale = lerpf(Game.time_scale, SLOW if on else 1.0, 1.0 - exp(-real_dt * (16.0 if on else 7.0)))
	if not on and Game.time_scale > 0.995: Game.time_scale = 1.0
