shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;
// Stage terrain: four PBR layers blended by splat weights (vertex COLOR: r mud, g rock,
// b path, a moss) and by slope (steep = rock). Height-aware blending uses each layer's
// brightness as a stand-in height so edges break up naturally instead of fading.
// Rock is triplanar (cliffs don't stretch). Tiling is broken up by sampling every
// layer at two scales and by a large-scale colour variation. Ground near the water
// line gets darker and glossier (wet).

uniform sampler2D grass_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D grass_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D grass_rough : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform sampler2D mud_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D mud_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D mud_rough : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform sampler2D rock_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D rock_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D rock_rough : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform sampler2D path_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D path_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D path_rough : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform sampler2D macro_noise : hint_default_white, filter_linear_mipmap, repeat_enable;

uniform vec4 grass_tint : source_color = vec4(1.0);
uniform vec4 mud_tint : source_color = vec4(1.0);
uniform vec4 rock_tint : source_color = vec4(1.0);
uniform vec4 path_tint : source_color = vec4(1.0);
uniform vec4 moss_tint : source_color = vec4(0.32, 0.38, 0.16, 1.0);

uniform float grass_scale = 0.28;   // repeats per metre
uniform float mud_scale = 0.3;
uniform float rock_scale = 0.12;
uniform float path_scale = 0.35;
uniform float rock_slope_start = 0.32;
uniform float rock_slope_end = 0.55;
uniform float blend_sharpness = 6.0;
uniform float water_level = -0.6;
uniform float wet_band = 0.5;
uniform int debug_mode = 0;

varying vec3 wpos;
varying vec3 wnrm;

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wnrm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

// Two scales mixed by a noise so the repeat pattern doesn't show.
#define TWO_SCALE(t, uv, m) mix(texture(t, uv), texture(t, (uv) * 0.37 + vec2(0.31, 0.77)), m)
// Triplanar (cliffs): weights from the world normal.
#define TRIPLANAR(t, p, w, s) (texture(t, (p).zy * (s)) * (w).x + texture(t, (p).xz * (s)) * (w).y + texture(t, (p).xy * (s)) * (w).z)

void fragment() {
	vec2 p = wpos.xz;
	float macro = texture(macro_noise, p * 0.006).r;
	float macro2 = texture(macro_noise, p * 0.021 + vec2(0.5)).r;
	float m = smoothstep(0.35, 0.65, macro2);

	vec4 ga = TWO_SCALE(grass_albedo, p * grass_scale, m) * grass_tint;
	vec3 gn = TWO_SCALE(grass_normal, p * grass_scale, m).rgb;
	float gr = TWO_SCALE(grass_rough, p * grass_scale, m).g;
	vec4 ma = TWO_SCALE(mud_albedo, p * mud_scale, m) * mud_tint;
	vec3 mn = TWO_SCALE(mud_normal, p * mud_scale, m).rgb;
	float mr = TWO_SCALE(mud_rough, p * mud_scale, m).g;
	vec4 pa = texture(path_albedo, p * path_scale) * path_tint;
	vec3 pn = texture(path_normal, p * path_scale).rgb;
	float pr = texture(path_rough, p * path_scale).g;
	vec3 tw = pow(abs(wnrm), vec3(4.0));
	tw /= (tw.x + tw.y + tw.z);
	vec4 ra = TRIPLANAR(rock_albedo, wpos, tw, rock_scale) * rock_tint;
	vec3 rn = texture(rock_normal, p * rock_scale).rgb;
	float rr = TRIPLANAR(rock_rough, wpos, tw, rock_scale).g;

	float slope = 1.0 - wnrm.y;
	float w_rock = clamp(smoothstep(rock_slope_start, rock_slope_end, slope) + COLOR.g, 0.0, 1.0);
	float w_mud = COLOR.r;
	float w_path = COLOR.b;
	// Height-aware weights: brighter texels poke through first.
	float hg = dot(ga.rgb, vec3(0.333)) + 0.15;
	float hm = dot(ma.rgb, vec3(0.333));
	float hp = dot(pa.rgb, vec3(0.333)) + 0.1;
	float hr = dot(ra.rgb, vec3(0.333)) + 0.05;
	vec4 wts = vec4(
		(1.0 - max(max(w_mud, w_path), w_rock)) * (0.5 + hg),
		w_mud * (0.5 + hm),
		w_path * (0.5 + hp),
		w_rock * (0.5 + hr));
	wts = pow(max(wts, vec4(0.0)) + 0.0001, vec4(blend_sharpness));
	wts /= max(wts.x + wts.y + wts.z + wts.w, 1e-6);

	vec3 alb = ga.rgb * wts.x + ma.rgb * wts.y + pa.rgb * wts.z + ra.rgb * wts.w;
	vec3 nm = gn * wts.x + mn * wts.y + pn * wts.z + rn * wts.w;
	float rough = gr * wts.x + mr * wts.y + pr * wts.z + rr * wts.w;

	// Moss on top of rock (flat-ish rock faces) and where painted.
	float moss = clamp(COLOR.a + wts.w * (1.0 - smoothstep(0.1, 0.35, slope)) * 0.8, 0.0, 1.0) * smoothstep(0.4, 0.7, macro + hr * 0.3);
	alb = mix(alb, moss_tint.rgb * (0.6 + ga.rgb), moss * 0.85);

	// Large-scale colour variation (patches of drier / lusher ground).
	alb *= mix(vec3(0.86, 0.9, 0.82), vec3(1.08, 1.04, 0.95), macro);

	// Wet near the water line.
	float wet = 1.0 - smoothstep(water_level, water_level + wet_band, wpos.y);
	alb *= mix(1.0, 0.55, wet);
	rough = mix(rough, 0.18, wet * 0.85);

	ALBEDO = alb;
	if (debug_mode == 1) { ALBEDO = wts.xyz; }
	if (debug_mode == 3) { ALBEDO = vec3(COLOR.rgb); }
	if (debug_mode != 2) { NORMAL_MAP = nm; }
	NORMAL_MAP_DEPTH = 1.0;
	ROUGHNESS = rough;
	SPECULAR = 0.35;
}
