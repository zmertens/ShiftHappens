uniform float time;
uniform float pulse;
uniform vec2 origin;
uniform float aspect;
uniform float glow;

// Cozy diorama grade: warm tint, vignette, a ripple that radiates from each
// finished tile, and gentle twinkle while a level is complete.
vec4 effect(vec4 color, Image scene, vec2 uv, vec2 screen_coords) {
    vec2 delta = (uv - origin) * vec2(aspect, 1.0);
    float radius = length(delta);
    float wave = sin(clamp(pulse, 0.0, 1.0) * 3.14159265);
    float band = (radius - pulse * 1.1) * 9.0;
    float ring = exp(-band * band) * wave;
    vec2 offset = delta / max(radius, 0.001) * ring * 0.012;
    offset.x /= aspect;
    vec3 rgb = Texel(scene, clamp(uv - offset, 0.0, 1.0)).rgb;

    float luma = dot(rgb, vec3(0.299, 0.587, 0.114));
    rgb = mix(vec3(luma), rgb, 1.12) * vec3(1.04, 1.0, 0.94);
    rgb += vec3(1.0, 0.85, 0.5) * ring * 0.25;
    rgb += glow * 0.07 * (0.5 + 0.5 * sin(time * 3.0 + uv.x * 40.0 + uv.y * 25.0));

    float vignette = 1.0 - smoothstep(0.45, 1.0, length((uv - 0.5) * vec2(1.0, 1.1)));
    rgb *= mix(0.72, 1.0, vignette);
    return vec4(rgb, 1.0) * color;
}
