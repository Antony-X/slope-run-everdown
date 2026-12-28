shader_type spatial;
// Rival balls: dark glass, two glowing bands that make the rolling readable, a bright rim.
render_mode unshaded, shadows_disabled;
varying vec3 local;
varying flat vec3 tint;
varying flat float shown;

void vertex() {
	local = VERTEX;
	tint = COLOR.rgb;
	shown = INSTANCE_CUSTOM.x;
}

float line(float d, float w) {
	float a = fwidth(d) * 1.2;
	return 1.0 - smoothstep(w - a, w + a, abs(d));
}

void fragment() {
	vec3 p = normalize(local);
	float rim = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 2.2);
	float bands = max(line(p.x, 0.10), line(p.y, 0.07));
	float caps = 1.0 - smoothstep(0.42, 0.46, length(p.yz) );
	vec3 col = tint * 0.16;
	col += tint * bands * 2.6;
	col += mix(tint, vec3(1.0), 0.6) * caps * 1.8;
	col += tint * rim * 2.2;
	ALBEDO = col;
	if (shown < 0.5 || length(VERTEX) < 6.0) discard;   // never in front of the lens
}
