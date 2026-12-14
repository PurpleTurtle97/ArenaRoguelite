shader_type spatial;
render_mode blend_mix, depth_draw_always, cull_back, diffuse_burley, specular_schlick_ggx;
// Murky marsh water: dark brown-green, clearer and lighter at the shore (depth fade),
// slow ripples from two scrolling noise normals, glossy so it catches the sky and sun.

uniform vec4 deep_color : source_color = vec4(0.07, 0.085, 0.06, 1.0);
uniform vec4 shallow_color : source_color = vec4(0.22, 0.24, 0.17, 1.0);
uniform sampler2D ripple : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D depth_tex : hint_depth_texture, filter_linear;
uniform float depth_fade = 0.9;     // metres to go from shallow to deep colour
uniform float edge_fade = 0.18;     // metres of soft shoreline
uniform float ripple_scale = 0.08;
uniform float ripple_speed = 0.02;

varying vec3 wpos;

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	float depth = texture(depth_tex, SCREEN_UV).r;
	vec4 world = INV_VIEW_MATRIX * INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, depth, 1.0);
	world.xyz /= world.w;
	float water_depth = max(wpos.y - world.y, 0.0);
	float t = smoothstep(0.0, depth_fade, water_depth);
	vec2 uv = wpos.xz * ripple_scale;
	vec3 n1 = texture(ripple, uv + vec2(TIME * ripple_speed, TIME * ripple_speed * 0.6)).rgb;
	vec3 n2 = texture(ripple, uv * 1.7 - vec2(TIME * ripple_speed * 0.8, -TIME * ripple_speed * 0.3)).rgb;
	ALBEDO = mix(shallow_color.rgb, deep_color.rgb, t);
	NORMAL_MAP = normalize(mix(n1, n2, 0.5));
	NORMAL_MAP_DEPTH = 0.35;
	ROUGHNESS = 0.06;
	METALLIC = 0.0;
	SPECULAR = 0.6;
	ALPHA = clamp(smoothstep(0.0, edge_fade, water_depth) * mix(0.55, 0.92, t), 0.0, 1.0);
}
