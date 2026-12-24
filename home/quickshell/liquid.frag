#version 440

// A liquid in a vessel with rounded ends: a level as a rolling surface with
// bubbles rising through it. Lying down it is a meter, upright a tank.

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec2 size;
    float level;        // 0 empty, 1 full
    float upright;      // 1 fills from the bottom, 0 from the left
    float time;         // seconds
    float stir;         // 0 calm; more makes the surface roll higher
    float radius;
    vec4 tint;          // the liquid
    vec4 back;          // the empty vessel
    vec4 spark;         // the bubbles
};

float box(vec2 p, vec2 half_, float r) {
    r = min(r, min(half_.x, half_.y));
    vec2 q = abs(p - half_) - half_ + r;
    return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - r;
}

float hash(float n) {
    return fract(sin(n * 12.9898) * 43758.5453);
}

void main() {
    vec2 p = qt_TexCoord0 * size;
    bool up = upright > 0.5;
    // `along` runs from the vessel's foot to its far end, `across` the other way.
    float along = up ? size.y - p.y : p.x;
    float across = up ? p.x : p.y;
    float reach = up ? size.y : size.x;
    float width = up ? size.x : size.y;

    float swell = min(width * 0.12, 2.5) * (1.0 + 3.0 * stir);
    float surface = level * reach + swell * sin(across / width * 6.2832 + time * 2.6) * step(level, 0.995);
    float wet = clamp(surface - along + 0.5, 0.0, 1.0) * step(0.002, level);

    vec4 colour = mix(vec4(back.rgb * back.a, back.a), vec4(tint.rgb * tint.a, tint.a), wet);

    for (int i = 0; i < 4; i++) {
        float seed = float(i) + 1.0;
        float t = fract(time * (0.22 + 0.13 * hash(seed)) + hash(seed * 7.0));
        float at = t * max(0.0, level * reach - 3.0);
        float lane = width * (0.28 + 0.44 * hash(seed * 3.0)) + sin(time * 2.2 + seed) * width * 0.06;
        float r = max(0.8, width * (0.07 + 0.06 * hash(seed * 5.0)));
        float d = length(vec2(along - at, across - lane));
        float bubble = (1.0 - smoothstep(r - 0.5, r + 0.5, d)) * sin(t * 3.1416) * wet;
        colour = mix(colour, vec4(spark.rgb, 1.0), bubble * 0.85);
    }

    float inside = clamp(0.5 - box(p, size * 0.5, radius), 0.0, 1.0);
    fragColor = colour * inside * qt_Opacity;
}
