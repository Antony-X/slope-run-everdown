shader_type spatial;
// Contact shadow with the ball's light around it, bent to follow the ramp under the ball.
render_mode unshaded, blend_premul_alpha, cull_disabled, depth_draw_never, shadows_disabled;
uniform vec2 bend = vec2(0.0);   // second derivative across and along
uniform float height = 0.0;      // gap between ball and ramp
uniform float heat = 0.0;
uniform float load = 0.0;
uniform float flash = 0.0;
varying vec2 v_p;

void vertex() {
	v_p = VERTEX.xz;
	VERTEX.y += 0.5 * (bend.x * v_p.x * v_p.x + bend.y * v_p.y * v_p.y) + 0.05 + 0.012 * dot(v_p, v_p);
}

void fragment() {
	float r = length(v_p);
	float h = clamp(heat / 5.0, 0.0, 1.0);
	float close = exp(-height * 0.5);
	float edge = smoothstep(4.0, 2.2, r);
	float size = 0.75 + height * 0.10;
	float shadow = exp(-pow(r / size, 2.0)) * mix(0.55, 0.92, close) * exp(-height * 0.05);
	float light = 1.0 / (1.0 + pow(r / 0.95, 4.0)) * smoothstep(0.35, 1.15, r) * close;
	light += exp(-r * 1.1) * 0.25 * close;
	vec3 col = mix(vec3(0.0, 0.42, 1.0), vec3(0.22, 0.68, 1.0), clamp(h * 0.4 + load * 0.3 + flash * 0.4, 0.0, 1.0));
	ALBEDO = col * light * (0.34 + h * 0.12 + load * 0.14 + flash * 0.2) * edge;
	ALPHA = shadow * edge;
}
