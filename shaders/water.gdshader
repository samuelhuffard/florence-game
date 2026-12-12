shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;
// The Arno: murky green-brown, slow ripples, a bright sheen where the sky hits it.

uniform vec3 deep_color : source_color = vec3(0.10, 0.20, 0.17);
uniform vec3 shallow_color : source_color = vec3(0.26, 0.38, 0.30);
uniform float flow_speed = 0.35;

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1, 0)), f.x), mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), f.x), f.y);
}

float height(vec2 p, float t) {
	// the river runs west to east, so drift the ripples along x
	vec2 q = p + vec2(t * flow_speed, 0.0);
	return vnoise(q * 0.6) * 0.5 + vnoise(q * 1.7 + 11.0) * 0.3 + vnoise(q * 4.1 - 3.0) * 0.2;
}

varying vec3 world_pos;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 p = world_pos.xz;
	float t = TIME;
	float e = 0.12;
	float h0 = height(p, t);
	float hx = height(p + vec2(e, 0.0), t);
	float hz = height(p + vec2(0.0, e), t);
	vec3 n = normalize(vec3((h0 - hx) * 1.6, 1.0, (h0 - hz) * 1.6));
	NORMAL = normalize((VIEW_MATRIX * vec4(n, 0.0)).xyz);
	float mixv = smoothstep(0.35, 0.8, h0);
	ALBEDO = mix(deep_color, shallow_color, mixv);
	ROUGHNESS = 0.06;
	SPECULAR = 0.9;
	METALLIC = 0.0;
	ALPHA = 0.93;
}
