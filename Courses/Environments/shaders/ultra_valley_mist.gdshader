shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, unshaded, fog_disabled;

uniform vec3 mist_bot_col : source_color = vec3(0.84, 0.89, 0.96);
uniform vec3 mist_top_col : source_color = vec3(0.97, 0.98, 1.00);

varying vec2 v_uv;

vec2 hash2(vec2 p) {
	p = vec2(dot(p, vec2(127.1, 311.7)), dot(p, vec2(269.5, 183.3)));
	return -1.0 + 2.0 * fract(sin(p) * 43758.5453123);
}

float gnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(dot(hash2(i + vec2(0.0, 0.0)), f - vec2(0.0, 0.0)),
	               dot(hash2(i + vec2(1.0, 0.0)), f - vec2(1.0, 0.0)), u.x),
	           mix(dot(hash2(i + vec2(0.0, 1.0)), f - vec2(0.0, 1.0)),
	               dot(hash2(i + vec2(1.0, 1.0)), f - vec2(1.0, 1.0)), u.x), u.y);
}

void vertex() {
	v_uv = UV;
}

void fragment() {
	float v_edge = smoothstep(0.0, 0.34, v_uv.y) * smoothstep(1.0, 0.52, v_uv.y);
	vec2 drift = vec2(v_uv.x * 9.0 + TIME * 0.0028, v_uv.y * 2.2);
	float c1 = gnoise(drift) * 0.5 + 0.5;
	float c2 = gnoise(drift * 2.5 + vec2(3.7, 1.9)) * 0.5 + 0.5;
	float wisp = smoothstep(0.40, 0.80, c1 * 0.65 + c2 * 0.35);
	float alpha = v_edge * wisp * 0.50;
	if (alpha < 0.01) {
		discard;
	}
	ALBEDO = mix(mist_bot_col, mist_top_col, v_uv.y);
	ALPHA = alpha;
}
