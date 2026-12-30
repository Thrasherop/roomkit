shader_type spatial;
render_mode cull_disabled, unshaded, fog_disabled;
// The parts that shine by themselves. UV.x is how much brighter than its colour: "glow" materials are 1.1.
void vertex() { vec3 c = COLOR.rgb * UV.x; COLOR.rgb = OUTPUT_IS_SRGB ? c : mix(pow((c + vec3(0.055)) * (1.0 / 1.055), vec3(2.4)), c * (1.0 / 12.92), lessThan(c, vec3(0.04045))); }
void fragment() { ALBEDO = COLOR.rgb; }
