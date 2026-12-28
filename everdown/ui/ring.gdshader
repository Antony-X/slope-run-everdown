shader_type canvas_item;
// Launch ring round the ball. The arc fills with load; the outer arc closes in and touches it at the edge: let go then.
uniform float fill = 0.0;      // 0..1 load
uniform float gap = 1.0;       // 1 = the edge is far, 0 = now
uniform float now = 0.0;       // 0..1 the perfect moment
uniform float burst = 0.0;     // 0..1 after letting go
uniform float alpha = 0.0;
uniform vec4 ink : source_color = vec4(1.0);

const float R = 0.5;
const float SPAN = 2.2;        // radians each way from the bottom, the top stays open for the view ahead

float band(float r, float at, float half_w, float px) {
	return 1.0 - smoothstep(half_w - px, half_w + px, abs(r - at));
}

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float r = length(p);
	float a = abs(atan(p.x, p.y));
	float px = fwidth(r);
	float open = 1.0 - smoothstep(SPAN - 0.25, SPAN, a);
	float track = band(r, R, 0.006, px) * 0.28 * open;
	float edge = fill * SPAN;
	float arc = band(r, R, 0.016 + 0.007 * now, px) * (1.0 - smoothstep(edge - 0.02, edge + 0.02, a)) * step(0.01, fill);
	float lip = band(r, R + 0.42 * gap, 0.007, px) * open * (1.0 - gap) * 0.9;
	float wave = band(r, R + 0.4 * burst, 0.02 * (1.0 - burst) + 0.002, px) * open * (1.0 - burst) * step(0.001, burst);
	float m = max(max(track, arc), max(lip, wave));
	// A soft dark edge keeps the ring readable on bright ramps.
	float under = max(band(r, R, 0.05, 0.03) * (1.0 - smoothstep(edge, edge + 0.05, a)) * step(0.01, fill), wave) * 0.35;
	float total = max(m, under);
	vec3 tint = mix(ink.rgb, vec3(1.0), max(now, arc * 0.35));
	COLOR = vec4(tint * m / max(total, 0.001), total * alpha);
}
