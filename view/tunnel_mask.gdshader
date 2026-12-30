shader_type canvas_item;
render_mode unshaded;

// 只作用于车辆。车头和每节车厢按世界位置分别裁切，缩放不改变洞口。
uniform sampler2D hills : filter_linear, repeat_disable;
uniform vec2 world_size;
varying vec2 map_uv;

void vertex() {
	map_uv = (MODEL_MATRIX * vec4(VERTEX, 0.0, 1.0)).xy / world_size;
}

void fragment() {
	float inside = texture(hills, map_uv).r;
	COLOR.a *= 1.0 - smoothstep(0.04, 0.96, inside);
}
