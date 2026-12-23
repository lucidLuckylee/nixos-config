#version 440

// The bar's pane as one field: the strip, the frame it grows around the screen
// on the stage and the drawer of an open menu. They are joined by a smooth
// union, so each flows out of the other, and the line along the edge, the
// glow beyond it and the scanlines all follow the one shape.

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec2 size;
    float stage;        // 0 the strip alone, 1 the frame all round
    vec4 hole;          // x, y, width, height of what the pane leaves open
    float holeRadius;
    vec4 drawer;        // x, y, width, height
    float drawerRadius;
    float smoothing;    // how far apart two edges start to flow together
    vec4 fill;
    vec4 line;
    vec4 glow;
    float glowStrength;
    vec4 scan;
    float scanStrength;
    float paneOpacity;  // below 1 the windows and the wallpaper show through
};

// Distance to a rounded box, negative inside.
float box(vec2 p, vec4 r, float radius) {
    vec2 half_ = r.zw * 0.5;
    radius = min(radius, min(half_.x, half_.y));
    vec2 q = abs(p - r.xy - half_) - half_ + radius;
    return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - radius;
}

float join(float a, float b, float k) {
    float h = clamp(0.5 + 0.5 * (b - a) / k, 0.0, 1.0);
    return mix(b, a, h) - k * h * (1.0 - h);
}

void main() {
    vec2 p = qt_TexCoord0 * size;

    // Negative inside the pane: everything but the hole, and the drawer.
    float tray = box(p, drawer, drawerRadius);
    float d = join(-box(p, hole, holeRadius), tray, smoothing);
    // The strip and the drawer alone: until the stage is set, only they glow,
    // not the frame that still stands just off the screen.
    float strip = join(p.y - hole.y, tray, smoothing);

    float inside = clamp(0.5 - d, 0.0, 1.0);
    float edge = clamp(1.0 - abs(d + 0.5), 0.0, 1.0);

    // Every third row is lit, and the top of the screen lights the pane below it.
    // Below the strip, where menus are read, the scanlines are calmer.
    float calm = p.y > hole.y ? 0.35 : 1.0;
    float lit = (mod(floor(p.y), 3.0) < 1.0 ? scanStrength * calm : 0.0) + 0.35 * clamp(1.0 - p.y / 12.0, 0.0, 1.0);
    vec3 pane = mix(mix(fill.rgb, scan.rgb, min(1.0, lit)), line.rgb, edge);

    float reach = mix(max(strip, 0.0), max(d, 0.0), clamp(stage, 0.0, 1.0));
    float halo = glowStrength * exp(-reach / 14.0) * (1.0 - inside);
    // The line along the edge stays solid, or the pane would lose its outline.
    float alpha = mix(paneOpacity, 1.0, edge);
    fragColor = (vec4(pane * alpha, alpha) * inside + vec4(glow.rgb, 1.0) * halo) * qt_Opacity;
}
