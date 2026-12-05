shader_type canvas_item;

uniform sampler2D splat_mask : filter_linear, repeat_disable;
uniform sampler2D tex_dirt : filter_nearest, repeat_enable;
uniform sampler2D tex_snow : filter_nearest, repeat_enable;
uniform sampler2D tex_cobble : filter_nearest, repeat_enable;
uniform sampler2D tex_water : filter_nearest, repeat_enable;

uniform vec2 map_size = vec2(1672.0, 941.0);
uniform float tile_px = 32.0;
uniform float pixel_snap = 2.0;

uniform float ground_brightness : hint_range(0.0, 2.0) = 1.06;
uniform float ground_saturation : hint_range(0.0, 2.0) = 0.85;
uniform float ground_contrast : hint_range(0.0, 2.0) = 0.88;
uniform vec4 ground_tint : source_color = vec4(0.92, 0.94, 1.0, 1.0);

float hash21(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

float value_noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	float a = hash21(i);
	float b = hash21(i + vec2(1.0, 0.0));
	float c = hash21(i + vec2(0.0, 1.0));
	float d = hash21(i + vec2(1.0, 1.0));
	return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

float sample_snow_field(vec2 px_pos) {
	vec2 uv_s = (px_pos + 0.5 * pixel_snap) / map_size;
	float r = texture(splat_mask, clamp(uv_s, vec2(0.0), vec2(1.0))).r;
	float n = value_noise(px_pos / 14.0) * 0.65 + value_noise(px_pos / 6.0) * 0.35;
	return r + (n - 0.5) * 0.16;
}

void fragment() {
	// 1. Привязка координат к пиксельной сетке (16-битная чёткость без мыла и пропуска текселей)
	vec2 art_px = floor(UV * map_size / pixel_snap);
	vec2 snapped_px = art_px * pixel_snap;
	vec2 snapped_uv = (snapped_px + 0.5 * pixel_snap) / map_size;
	vec2 tile_uv = (art_px + 0.5) / tile_px;

	vec3 mask = texture(splat_mask, clamp(snapped_uv, vec2(0.0), vec2(1.0))).rgb;

	// 2. Базовая земля с лёгкой макро-вариацией, чтобы убрать ощущение повтора тайла
	vec3 dirt_col = texture(tex_dirt, tile_uv).rgb;
	float macro_var = value_noise(snapped_px / 96.0) * 0.65 + value_noise(snapped_px / 36.0) * 0.35;
	dirt_col *= mix(0.92, 1.07, macro_var);
	vec3 final_rgb = dirt_col;

	// 3. Высотное смешивание брусчатки по яркости камней (целые камни на краях, без углов 90°)
	vec3 cobble_col = texture(tex_cobble, tile_uv).rgb;
	float cobble_luma = dot(cobble_col, vec3(0.299, 0.587, 0.114));
	float stone_height = clamp((cobble_luma - 0.17) * 1.75, 0.0, 1.0);
	float stone_jitter = (value_noise(snapped_px / 18.0) - 0.5) * 0.14;
	float stone_score = mask.g * 1.38 + stone_height * 0.64 + stone_jitter - 0.84;

	if (stone_score > 0.0) {
		final_rgb = cobble_col;
	} else if (stone_score > -0.09 && mask.g > 0.22) {
		// Тонкая тёмная каёмка грунта вокруг выступающих краёв камней
		final_rgb *= 0.72;
	}

	// 4. Органические сугробы со скруглённой кромкой и тёмным контуром 1-2 px под краем
	float snow_here = sample_snow_field(snapped_px);
	float snow_above_1 = sample_snow_field(snapped_px - vec2(0.0, pixel_snap));
	float snow_above_2 = sample_snow_field(snapped_px - vec2(0.0, pixel_snap * 2.0));
	float snow_below_1 = sample_snow_field(snapped_px + vec2(0.0, pixel_snap));
	float snow_thresh = 0.46;

	if (snow_here > snow_thresh) {
		vec3 snow_col = texture(tex_snow, tile_uv).rgb;
		// Лёгкая холодная тень по самому нижнему пикселю сугроба для объёма
		if (snow_below_1 <= snow_thresh) {
			snow_col = mix(snow_col, vec3(0.56, 0.63, 0.80), 0.36);
		}
		final_rgb = snow_col;
	} else if (snow_above_1 > snow_thresh || snow_here > (snow_thresh - 0.055)) {
		// Чёткий 1 px тёмный контур под сугробом и по краю
		final_rgb = mix(final_rgb * 0.42, vec3(0.09, 0.11, 0.17), 0.55);
	} else if (snow_above_2 > snow_thresh) {
		// Второй мягкий пиксель падающей тени под кромкой сугроба
		final_rgb *= 0.74;
	}

	// 5. Каменистый береговой уступ, кромка пены и пиксельная рябь северной воды
	float shore_noise = value_noise(snapped_px / 14.0) * 0.7 + value_noise(snapped_px / 6.0) * 0.3;
	float water_val = mask.b + (shore_noise - 0.5) * 0.09;

	if (water_val > 0.64) {
		// Пиксельная рябь воды (сдвиг кратен целому текселю)
		float wave_shift = floor(sin(snapped_px.y * 0.08 + TIME * 1.35 + snapped_px.x * 0.015) * 1.35) / tile_px;
		vec2 water_uv = tile_uv + vec2(wave_shift, 0.0);
		vec3 water_col = texture(tex_water, water_uv).rgb;

		// Лёгкие мерцающие блики на воде
		float glint = value_noise(vec2(snapped_px.x / 18.0 + floor(TIME * 2.0) * 0.35, snapped_px.y / 6.0));
		if (glint > 0.88 && water_val > 0.70) {
			water_col = mix(water_col, vec3(0.62, 0.76, 0.88), 0.35);
		}
		final_rgb = water_col;
	} else if (water_val > 0.56) {
		// Пиксельная пена прибоя вдоль уреза воды
		float foam_wave = sin(snapped_px.x * 0.08 + TIME * 1.8) * 0.03;
		vec3 water_edge = texture(tex_water, tile_uv).rgb;
		if (water_val + foam_wave > 0.585) {
			final_rgb = mix(water_edge, vec3(0.74, 0.84, 0.94), 0.72);
		} else {
			final_rgb = vec3(0.08, 0.12, 0.19);
		}
	} else if (water_val > 0.25) {
		// Каменистый береговой уступ со снежной шапкой по верхней кромке
		vec2 cliff_uv = vec2(tile_uv.x, (art_px.y * 1.35 + 0.5) / tile_px);
		vec3 cliff_rock = texture(tex_cobble, cliff_uv).rgb;
		float cliff_depth = clamp((water_val - 0.25) / 0.31, 0.0, 1.0);
		cliff_rock *= mix(vec3(0.64, 0.68, 0.78), vec3(0.38, 0.44, 0.56), cliff_depth);
		if (water_val < 0.29 || water_val > 0.53) {
			cliff_rock *= 0.52;
		} else if (water_val < 0.34 && mask.r > 0.22 && shore_noise > 0.42) {
			cliff_rock = mix(cliff_rock, texture(tex_snow, tile_uv).rgb, 0.82);
		}
		final_rgb = cliff_rock;
	}

	// 6. Тон земли (управляется из village_location.gd)
	float luma = dot(final_rgb, vec3(0.2126, 0.7152, 0.0722));
	final_rgb = mix(vec3(luma), final_rgb, ground_saturation);
	final_rgb = (final_rgb - 0.5) * ground_contrast + 0.5;
	final_rgb = final_rgb * ground_brightness * ground_tint.rgb;

	COLOR = vec4(clamp(final_rgb, 0.0, 1.0), ground_tint.a);
}
