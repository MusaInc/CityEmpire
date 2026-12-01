shader_type spatial;
render_mode cull_disabled, alpha_to_coverage;

#include "res://src/player/third_party/hair_shading/direct_hair_bsdf.gdshaderinc"

uniform sampler2D albedo_map : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D control_map : filter_linear_mipmap, repeat_enable;
uniform sampler2D detail_map : filter_linear_mipmap, repeat_enable;
uniform vec3 pigment : source_color = vec3(0.22, 0.14, 0.10);
uniform vec3 tint = vec3(1.0);
uniform vec3 scalp_tint = vec3(0.18, 0.07, 0.04);
uniform bool strand_cards = false;
uniform bool fade_hairline = false;
uniform float coverage_cutoff = 0.28;
varying vec3 strand_axis;

void fragment() {
	vec4 strand = texture(albedo_map, UV);
	vec4 control = texture(control_map, UV);
	vec4 detail = texture(detail_map, UV);
	float distance_fade = strand_cards ? smoothstep(4.0, 9.0, length(VERTEX)) * mix(0.8, 1.0, UV2.y) : 0.0;
	float coverage = strand.a * UV2.x * (1.0 - distance_fade);
	float width = clamp(fwidth(coverage), 0.07, 0.24);
	ALPHA = smoothstep(coverage_cutoff - width, coverage_cutoff + width, coverage);
	ALPHA_SCISSOR_THRESHOLD = 0.50;
	ALPHA_ANTIALIASING_EDGE = 0.22;
	ALPHA_TEXTURE_COORDINATE = UV * vec2(textureSize(albedo_map, 0));

	ALBEDO = strand.rgb * pigment * tint * mix(0.84, 1.10, control.a);
	if (fade_hairline) {
		ALBEDO = mix(ALBEDO, scalp_tint * 0.22, (1.0 - smoothstep(0.12, 0.70, UV2.x)) * 0.40);
	}
	AO = control.b;
	AO_LIGHT_AFFECT = 0.36;
	METALLIC = 0.0;
	ROUGHNESS = clamp(detail.a + (strand_cards ? -0.02 : 0.06), 0.45, 0.87);
	SPECULAR = 0.18;
	NORMAL_MAP = detail.rgb;
	NORMAL_MAP_DEPTH = strand_cards ? 0.24 : 0.16;
	strand_axis = normalize(BINORMAL * control.g + TANGENT * (control.r * 2.0 - 1.0));
}

void light() {
	float wrapped = max(0.0, (dot(NORMAL, LIGHT) + 0.45) / (1.45 * 1.45));
	vec3 scatter = direct_hair_scattering(clamp(ALBEDO, vec3(0.0), vec3(0.96)), ROUGHNESS,
		LIGHT, VIEW, normalize(strand_axis));
	DIFFUSE_LIGHT += ALBEDO * wrapped * LIGHT_COLOR * ATTENUATION * 0.78;
	SPECULAR_LIGHT += scatter * LIGHT_COLOR * ATTENUATION * SPECULAR_AMOUNT * 0.15;
}
