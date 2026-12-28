extends Control
## Five thin segments that fill with heat, and just above them the slow motion line, seen only while it is not full.
const GAP := 10.0
const H := 8.0
const TALL := 30.0     ## the line at the top, the segments at the bottom
var heat := 0.0
var slow := 1.0
var slow_alpha := 0.0
var lost := 0.0        ## 1..0 after a tier is lost
var lost_at := 0
var ink := Color.WHITE
var alt := Color.RED


func _draw() -> void:
	var w := (size.x - GAP * 4.0) / 5.0
	var y := size.y - H
	for i in 5:
		var r := Rect2(i * (w + GAP), y, w, H)
		draw_rect(r.grow(2.0), Color(0, 0, 0.03, 0.3))
		draw_rect(r, Color(1, 1, 1, 0.26))
		var f := clampf(heat - i, 0.0, 1.0)
		if f > 0.0: draw_rect(Rect2(r.position, Vector2(w * f, H)), ink)
		if lost > 0.0 and i == lost_at:
			draw_rect(Rect2(r.position + Vector2(0, (1.0 - lost) * 26.0), r.size), Color(alt, lost))
	if slow_alpha > 0.01:
		draw_rect(Rect2(-2.0, -2.0, size.x + 4.0, 8.0), Color(0, 0, 0.03, 0.3 * slow_alpha))
		draw_rect(Rect2(0.0, 0.0, size.x, 4.0), Color(1, 1, 1, 0.2 * slow_alpha))
		draw_rect(Rect2(0.0, 0.0, size.x * slow, 4.0), Color(1, 1, 1, 0.95 * slow_alpha))
