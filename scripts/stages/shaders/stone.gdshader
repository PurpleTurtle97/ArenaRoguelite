shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;
// Weathered stone for ruins, towers and anything built: triplanar PBR (no UVs needed,
// blocks of any size never stretch), moss creeping over upward-facing surfaces, grime
// near the ground, and slow colour variation so repeated blocks don't look identical.

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D rough_tex : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform sampler2D ao_tex : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform float ao_strength = 0.85;
uniform sampler2D moss_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D noise_tex : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform vec4 tint : source_color = vec4(1.0);
uniform vec4 moss_tint : source_color = vec4(0.55, 0.6, 0.35, 1.0);
uniform float scale = 0.45;          // repeats per metre
uniform float moss_amount = 0.65;
uniform float moss_scale = 0.35;
uniform float grime_height = 1.2;    // metres of dirt above the ground line
instance uniform float ground_y = -1000.0;  // set per object: world y where it meets the ground
uniform float normal_strength = 1.0;

varying vec3 wpos;
varying vec3 wnrm;

#define TRI(t, w, s) (texture(t, wpos.zy * (s)) * (w).x + texture(t, wpos.xz * (s)) * (w).y + texture(t, wpos.xy * (s)) * (w).z)

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wnrm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	vec3 w = pow(abs(wnrm), vec3(6.0));
	w /= (w.x + w.y + w.z);
	vec3 alb = TRI(albedo_tex, w, scale).rgb * tint.rgb;
	float rough = TRI(rough_tex, w, scale).g;
	alb *= mix(1.0, TRI(ao_tex, w, scale).r, ao_strength);   // deep mortar joints
	// Triplanar normal mapping (whiteout blend), result in world space.
	vec3 tx = texture(normal_tex, wpos.zy * scale).rgb * 2.0 - 1.0;
	vec3 ty = texture(normal_tex, wpos.xz * scale).rgb * 2.0 - 1.0;
	vec3 tz = texture(normal_tex, wpos.xy * scale).rgb * 2.0 - 1.0;
	tx.xy *= normal_strength; ty.xy *= normal_strength; tz.xy *= normal_strength;
	vec3 nx = vec3(tx.xy + wnrm.zy, abs(tx.z) * wnrm.x);
	vec3 ny = vec3(ty.xy + wnrm.xz, abs(ty.z) * wnrm.y);
	vec3 nz = vec3(tz.xy + wnrm.xy, abs(tz.z) * wnrm.z);
	vec3 n = normalize(nx.zyx * w.x + ny.xzy * w.y + nz.xyz * w.z);

	float var = texture(noise_tex, wpos.xz * 0.05 + wpos.y * 0.03).r;
	alb *= mix(0.82, 1.12, var);
	// Moss: on top faces, spilling a little down the sides.
	float up = n.y;
	float mn = texture(noise_tex, wpos.xz * 0.21 + vec2(wpos.y * 0.13)).r;
	float moss = smoothstep(0.35, 0.85, up + (mn - 0.5) * 0.9) * moss_amount;
	vec3 moss_c = texture(moss_tex, wpos.xz * moss_scale).rgb * moss_tint.rgb;
	alb = mix(alb, moss_c, moss);
	rough = mix(rough, 0.95, moss);
	// Grime near the ground.
	float grime = 1.0 - smoothstep(0.0, grime_height, wpos.y - ground_y);
	alb *= mix(1.0, 0.55, grime * (0.6 + mn * 0.4));

	ALBEDO = alb;
	ROUGHNESS = rough;
	NORMAL = normalize((VIEW_MATRIX * vec4(n, 0.0)).xyz);
	SPECULAR = 0.3;
}
