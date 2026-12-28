extends Node
## Keyboard, mouse and gamepad. The mouse moves the ball by exact metres, keys and stick push it. Also owns slow motion.
const MOUSE := 0.020              ## metres for one pixel
const SLOW := 0.4                 ## time scale in slow motion
var _key := 0.0


func _input(e: InputEvent) -> void:
	if e is InputEventMouseMotion and not Game.paused and not Game.dead:
		Game.ball.owed = clampf(Game.ball.owed + e.relative.x * MOUSE * float(Game.settings.mouse_sens), -9.0, 9.0)


func tick(real_dt: float) -> void:
	var key := float(Input.is_physical_key_pressed(KEY_D) or Input.is_physical_key_pressed(KEY_RIGHT)) \
		- float(Input.is_physical_key_pressed(KEY_A) or Input.is_physical_key_pressed(KEY_LEFT))
	var stick := Input.get_joy_axis(0, JOY_AXIS_LEFT_X)
	if absf(stick) > 0.12: key = clampf(key + stick * absf(stick), -1.0, 1.0)
	Game.steer = key
	var slow := Input.is_physical_key_pressed(KEY_SHIFT) or Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT) or Input.is_joy_button_pressed(0, JOY_BUTTON_X)
	slow_motion(slow, real_dt)


## In fast, out softly. An empty charge must refill a little before it works again.
func slow_motion(hold: bool, real_dt: float) -> void:
	var on := hold and not Game.paused and not Game.dead and Game.slow_charge > (0.0 if Game.slowmo else 0.15)
	Game.slowmo = on
	if not Game.paused: Game.slow_charge = clampf(Game.slow_charge + real_dt * (-0.32 if on else 0.1), 0.0, 1.0)
	Game.time_scale = lerpf(Game.time_scale, SLOW if on else 1.0, 1.0 - exp(-real_dt * (16.0 if on else 7.0)))
	if not on and Game.time_scale > 0.995: Game.time_scale = 1.0
