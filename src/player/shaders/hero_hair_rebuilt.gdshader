shader_type spatial;
render_mode cull_disabled, alpha_to_coverage;

uniform sampler2D albedo_map : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D control_map : filter_linear_mipmap, repeat_enable;
uniform sampler2D detail_map : filter_linear_mipmap, repeat_enable;
uniform vec3 pigment : source_color = vec3(0.25, 0.17, 0.12);
uniform vec3 tint = vec3(1.0);
uniform bool strand_cards = false;
uniform vec3 scalp_tint = vec3(0.18, 0.07, 0.04);
uniform float fade_strength = 0.65;
varying vec3 strand;
varying float fibre;

void fragment() {
	vec4 colour = texture(albedo_map, UV);
	vec4 control = texture(control_map, UV);
	vec4 detail = texture(detail_map, UV);
	// The finer silhouette cards merge into the continuous groom at distance.
	float distance_fade = strand_cards ? smoothstep(4.0, 9.0, -VERTEX.z) * mix(0.78, 1.0, UV2.y) : 0.0;
	float opacity = colour.a * UV2.x * (1.0 - distance_fade);
	// Remap around the cutout threshold so alpha-to-coverage can
	// represent subpixel edges while the no-MSAA path retains a depth-tested cutout.
	float cutoff = strand_cards ? 0.30 : 0.15;
	float edge_width = clamp(fwidth(opacity), 0.08, 0.30);
	ALPHA = smoothstep(cutoff - edge_width, cutoff + edge_width, opacity);
	ALPHA_SCISSOR_THRESHOLD = 0.50;
	ALPHA_ANTIALIASING_EDGE = 0.23;
	ALPHA_TEXTURE_COORDINATE = UV * vec2(textureSize(albedo_map, 0));

	vec3 dyed = colour.rgb * pigment * tint * mix(0.83, 1.05, control.a);
	float density = smoothstep(0.06, fade_strength, UV2.x);
	ALBEDO = mix(scalp_tint, dyed, density);
	AO = control.b;
	AO_LIGHT_AFFECT = 0.45;
	ROUGHNESS = detail.a;
	SPECULAR = 0.09;
	NORMAL_MAP = detail.rgb;
	NORMAL_MAP_DEPTH = strand_cards ? 0.21 : 0.16;
	strand = normalize(TANGENT * (control.r * 2.0 - 1.0) + BINORMAL * control.g);
	fibre = mix(0.78, 1.0, colour.r) * (1.0 - distance_fade * 0.4);
}

void light() {
	vec3 axis = normalize(strand);
	vec3 half_vector = normalize(LIGHT + VIEW);
	float along = dot(axis, half_vector);
	float primary = clamp(1.0 - (along - 0.12) * (along - 0.12), 0.0, 1.0);
	float secondary = clamp(1.0 - (along + 0.27) * (along + 0.27), 0.0, 1.0);
	float direct = dot(NORMAL, LIGHT);
	float wrap = clamp(direct * 0.68 + 0.32, 0.0, 1.0);
	float filament = sqrt(max(1.0 - dot(axis, LIGHT) * dot(axis, LIGHT), 0.0));
	float transmission = clamp(dot(-VIEW, LIGHT), 0.0, 1.0) * max(0.0, -direct);
	float glint = pow(primary, 18.0) * 0.011 + pow(secondary, 7.0) * 0.0065;
	DIFFUSE_LIGHT += ALBEDO * LIGHT_COLOR * ATTENUATION *
		(wrap * mix(0.77, 1.0, filament) + transmission * 0.12);
	SPECULAR_LIGHT += LIGHT_COLOR * ATTENUATION * glint * fibre *
		mix(vec3(0.7), vec3(0.98, 0.71, 0.47), secondary) * wrap * (1.22 - ROUGHNESS);
}
