extern number transition_progress;
extern vec2 origin;
extern number shift_direction;
extern number aspect_ratio;

vec4 effect(vec4 color, Image scene, vec2 uv, vec2 screen_coords) {
    float progress = clamp(transition_progress, 0.0, 1.0);
    float pulse = sin(progress * 3.14159265);
    vec2 delta = (uv - origin) * vec2(aspect_ratio, 1.0);
    float radius = length(delta);
    vec2 direction = delta / max(radius, 0.001);
    vec2 ripple = direction * sin(radius * 32.0 - progress * 18.0) * pulse * 0.025;
    ripple.x /= aspect_ratio;
    vec2 warped = clamp(uv + ripple, 0.0, 1.0);
    vec2 split = direction * pulse * 0.008 / vec2(aspect_ratio, 1.0);
    vec4 base = Texel(scene, warped);
    vec3 rgb = vec3(Texel(scene, clamp(warped + split, 0.0, 1.0)).r,
        base.g, Texel(scene, clamp(warped - split, 0.0, 1.0)).b);
    vec3 accent = shift_direction > 0.0 ? vec3(1.0, 0.72, 0.18) : vec3(0.65, 0.25, 1.0);
    float ring = exp(-pow((radius - progress * 1.8) * 12.0, 2.0));
    rgb += mix(vec3(0.05, 0.85, 1.0), accent, progress) * ring * pulse * 0.65;
    // Fully conceal the board swap at the midpoint with a single smooth pulse.
    float veil = pow(pulse, 12.0);
    rgb = mix(rgb, accent, veil);
    return vec4(rgb, mix(base.a, 1.0, veil)) * color;
}
