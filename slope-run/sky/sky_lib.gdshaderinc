// The sky as a function of direction, so everything far away can melt into it. Needs the globals g_up, g_mid, g_down, g_face, g_edge, g_alt and g_time.
const vec3 SUN = vec3(-0.327, 0.150, -0.933);

float hash2(vec2 p) {
	vec3 q = fract(vec3(p.xyx) * 0.1031);
	q += dot(q, q.yzx + 33.33);
	return fract((q.x + q.y) * q.z);
}

float vnoise(vec2 p) {
	vec2 i = floor(p), f = fract(p);
	f = f * f * f * (f * (f * 6.0 - 15.0) + 10.0);
	return mix(mix(hash2(i), hash2(i + vec2(1.0, 0.0)), f.x), mix(hash2(i + vec2(0.0, 1.0)), hash2(i + vec2(1.0, 1.0)), f.x), f.y);
}

float clouds(vec2 p) {
	float n = vnoise(p) * 0.55;
	p = mat2(vec2(0.8, 0.6), vec2(-0.6, 0.8)) * p * 2.1 + 3.7;
	n += vnoise(p) * 0.3;
	p = mat2(vec2(0.8, 0.6), vec2(-0.6, 0.8)) * p * 2.2 + 1.3;
	n += vnoise(p) * 0.15;
	p = mat2(vec2(0.8, 0.6), vec2(-0.6, 0.8)) * p * 2.3 + 5.1;
	return n + (vnoise(p) - 0.5) * 0.09;
}

// Gradient, sun and the light in the abyss. Cheap, used for reflections.
vec3 sky_soft(vec3 d) {
	float y = d.y;
	vec3 c = y > 0.0 ? mix(g_mid.rgb, g_up.rgb, pow(smoothstep(0.0, 0.75, y), 0.7)) : mix(g_mid.rgb, g_down.rgb, pow(smoothstep(0.0, 0.8, -y), 0.8));
	float s = max(dot(d, SUN), 0.0);
	float s2 = s * s, s6 = s2 * s2 * s2;
	return c + g_edge.rgb * g_mid.a * (s6 * 0.30 + pow(s, 90.0) * 0.6);
}

// Everything except the stars and the sun's disc.
vec3 sky(vec3 d) {
	vec3 c = sky_soft(d);
	// Long soft rays around the sun, turning slowly.
	if (g_mid.a > 0.01) {
		vec2 a = vec2(dot(d, vec3(0.9437, 0.0, -0.3308)), dot(d, vec3(0.0496, 0.9887, 0.1415)));
		float r = length(a) + 1e-4, s = max(dot(d, SUN), 0.0);
		float ray = vnoise(a / r * 5.0 + g_time * 0.05) * vnoise(a / r * 11.0 - g_time * 0.07 + 9.0);
		c += g_edge.rgb * g_mid.a * ray * s * s * smoothstep(0.1, 0.35, r) * 0.42;
	}
	// Slow light drifting in the abyss, seen as a floor of cloud far below.
	float down = smoothstep(0.02, 0.45, -d.y);
	vec2 p = d.xz / (abs(d.y) + 0.35);
	float n = clouds(p * 3.2 + vec2(g_time * 0.018, -g_time * 0.011));
	c *= 1.0 + down * g_down.a * (n - 0.54) * 1.9;
	c += mix(g_edge.rgb * 0.4, g_alt.rgb, g_up.a * (1.0 - g_mid.a)) * down * g_down.a * 0.16 * smoothstep(0.52, 0.85, n);
	// Curtains of light.
	float up = smoothstep(0.03, 0.22, d.y) * (1.0 - smoothstep(0.42, 0.95, d.y));
	if (g_face.a * up > 0.001) {
		float w = vnoise(p * 1.1 + g_time * 0.03) * 2.4;
		float r = abs(sin(p.x * 1.7 + w + p.y * 0.6));
		float band = pow(1.0 - r, 3.0);
		float rays = 0.55 + 0.45 * vnoise(vec2((p.x * 1.7 + w) * 9.0, p.y * 1.5 + g_time * 0.12));
		c += mix(g_edge.rgb, g_alt.rgb, smoothstep(0.12, 0.6, d.y)) * band * rays * up * g_face.a;
	}
	return c;
}
