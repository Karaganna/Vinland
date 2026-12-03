shader_type canvas_item;

uniform float saturation : hint_range(0.0, 2.0) = 0.72;
uniform float contrast : hint_range(0.0, 2.0) = 0.82;
uniform float brightness : hint_range(0.0, 2.0) = 0.94;
uniform vec4 tint_color : source_color = vec4(0.84, 0.90, 1.0, 1.0);

void fragment() {
	vec4 tex_color = texture(TEXTURE, UV) * COLOR;
	vec3 rgb = tex_color.rgb;

	float luma = dot(rgb, vec3(0.2126, 0.7152, 0.0722));
	rgb = mix(vec3(luma), rgb, saturation);
	rgb = (rgb - 0.5) * contrast + 0.5;
	rgb = rgb * brightness * tint_color.rgb;

	COLOR = vec4(clamp(rgb, 0.0, 1.0), tex_color.a * tint_color.a);
}
