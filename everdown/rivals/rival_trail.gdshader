shader_type spatial;
// One quad per piece of trail, turned to the camera. The first column of the transform carries: time laid down at both ends, width.
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled;
uniform float now = 0.0;
uniform float life = 1.1;
varying flat vec3 tint;
varying float glow;

void vertex() {
	vec3 a = MODEL_MATRIX[3].xyz;
	vec3 along = MODEL_MATRIX[2].xyz;
	vec3 p = a + along * VERTEX.z;
	float age = (now - mix(MODEL_MATRIX[0].x, MODEL_MATRIX[0].y, VERTEX.z)) / life;
	glow = clamp(1.0 - age, 0.0, 1.0);
	vec3 cam = CAMERA_POSITION_WORLD - p;
	vec3 side = normalize(cross(along + vec3(0.0, 1e-4, 0.0), cam) + vec3(1e-5));
	float w = max(mix(0.3, 0.75, smoothstep(15.0, 60.0, length(cam))), length(cam) * 0.0035) * MODEL_MATRIX[0].z * glow;
	p += side * VERTEX.x * w;
	POSITION = PROJECTION_MATRIX * VIEW_MATRIX * vec4(p, 1.0);
	tint = COLOR.rgb * mix(0.0, 1.0, smoothstep(8.0, 55.0, length(cam)));
}

void fragment() {
	float e = 1.0 - abs(UV.x * 2.0 - 1.0);
	ALBEDO = tint * (glow * glow * smoothstep(0.0, 0.7, e) * 0.9);
}
