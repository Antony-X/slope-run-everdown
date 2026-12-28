shader_type spatial;
// The best run so far: only an outline and two thin rings, so it never hides the way ahead.
render_mode unshaded, blend_add, depth_draw_never, shadows_disabled;
uniform float show = 0.0;
varying vec3 local;

void vertex() { local = VERTEX; }

void fragment() {
	vec3 p = normalize(local);
	float rim = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 3.0);
	float a = fwidth(p.x) * 1.5;
	float ring = 1.0 - smoothstep(0.03, 0.03 + a, abs(p.x));
	ALBEDO = vec3(0.75, 0.9, 1.0) * (rim * 0.9 + ring * 0.35) * show;
}
