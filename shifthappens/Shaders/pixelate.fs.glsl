// Level-transition effect over the composited frame. intensity fades 1 -> 0.
extern number intensity;

vec4 effect(vec4 color, Image scene, vec2 texture_coords, vec2 screen_coords) {
    // Same quantization as the original pixelate.frag, with the threshold driven by intensity.
    float factor = 1.0 / (intensity * 0.04 + 0.001);
    vec2 pos = (floor(texture_coords * factor) + 0.5) / factor;
    return vec4(Texel(scene, clamp(pos, 0.0, 1.0)).rgb, 1.0) * color;
}
