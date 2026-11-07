shader_type canvas_item;

// Recolours the grey gem art (GemDiamond / GemSquare / GemTriangle.png) and dims or lights it.
// The art's brightest facet (~0.82 grey) becomes the full tint colour, the darker facets and the outline keep their
// shading, so every colour still reads as a faceted gem.

uniform vec4 tint : source_color = vec4(1.0, 0.23, 0.23, 1.0);
// 0 = switched off (darkened), 1 = fully lit
uniform float lit : hint_range(0.0, 1.0) = 0.0;
// How bright the gem is while switched off (1 = no darkening)
uniform float unlit_brightness : hint_range(0.0, 1.0) = 0.65;

void fragment() {
	vec4 tex = texture(TEXTURE, UV);
	float l = dot(tex.rgb, vec3(0.299, 0.587, 0.114));

	vec3 body = tint.rgb * clamp(l / 0.82, 0.0, 1.0);
	// Lit: the brightest facets bleed a little towards white, like a gem catching the light
	vec3 lit_body = mix(body, vec3(1.0), smoothstep(0.78, 0.85, l) * 0.3);
	vec3 unlit_body = body * unlit_brightness;

	COLOR = vec4(mix(unlit_body, lit_body, lit), tex.a);
}
