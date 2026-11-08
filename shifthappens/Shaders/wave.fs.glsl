extern number intensity;
extern number phase;

vec4 effect(vec4 color, Image scene, vec2 texture_coords, vec2 screen_coords) {
    // The original wave.vert displaced sprite vertices; a full-screen quad has only four,
    // so the same sine/cosine field displaces the texture coordinates per fragment.
    vec2 amplitude = vec2(0.03, 0.03) * intensity;
    vec2 p = texture_coords * 40.0;
    vec2 uv = texture_coords;
    uv.x += cos(p.y + phase * 3.8) * amplitude.x + sin(p.y + phase * 6.3) * amplitude.x * 0.3;
    uv.y += sin(p.x + phase * 2.4) * amplitude.y + cos(p.x + phase * 5.2) * amplitude.y * 0.3;
    return Texel(scene, clamp(uv, 0.0, 1.0)) * color;
}
