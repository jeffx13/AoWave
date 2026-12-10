#version 440
#extension GL_GOOGLE_include_directive : enable
#include "manga.glsl"

// five panels of the next page slam down over the old one, each from its own side
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(binding = 1) uniform sampler2D old;
layout(binding = 2) uniform sampler2D next;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    // since it began, in seconds
    float t;
    // 5 points at this window's scale
    float gutter;
    vec2 area;
    vec4 paper;
    vec4 key;
};

vec4 now;

void panel(float i, vec2 a, vec2 b, vec2 c, vec2 d, vec2 way) {
    float g = clamp((t - i * 0.045) / 0.13, 0.0, 1.0);
    if (g <= 0.0) return;
    float e = 1.0 - (1.0 - g) * (1.0 - g) * (1.0 - g);
    vec2 off = way * (area * vec2(0.8, 0.6) * (1.0 - e) - sin(g * 3.14159) * 1.4 * gutter);
    vec2 p = qt_TexCoord0 * area - off;
    a *= area; b *= area; c *= area; d *= area;
    float far = min(min(within(p, a, b), within(p, b, c)), min(within(p, c, d), within(p, d, a)));
    if (far <= 0.0) return;
    vec4 seen = texture(next, p / area);
    vec4 fill = g < 1.0 ? seen + paper * (1.0 - seen.a) : vec4(0.0);
    float line = gutter * (1.0 - clamp((t - 0.32) / 0.07, 0.0, 1.0));
    float x = min(p.x, area.x - p.x), y = min(p.y, area.y - p.y);
    if (g >= 1.0 && min(x, y) <= far + 0.5) line = 0.0;
    now = mix(now, mix(key, fill, line > 0.0 ? solid(far - line) : 1.0), solid(far));
}

void main() {
    now = texture(old, qt_TexCoord0);
    panel(0.0, vec2(0.0, 0.0), vec2(0.57, 0.0), vec2(0.49, 0.39), vec2(0.0, 0.43), vec2(-1.0, 0.0));
    panel(1.0, vec2(0.57, 0.0), vec2(1.0, 0.0), vec2(1.0, 0.35), vec2(0.49, 0.39), vec2(1.0, 0.0));
    panel(2.0, vec2(0.0, 0.43), vec2(1.0, 0.35), vec2(1.0, 0.69), vec2(0.0, 0.74), vec2(-1.0, 0.0));
    panel(3.0, vec2(0.0, 0.74), vec2(0.43, 0.7185), vec2(0.37, 1.0), vec2(0.0, 1.0), vec2(0.0, 1.0));
    panel(4.0, vec2(0.43, 0.7185), vec2(1.0, 0.69), vec2(1.0, 1.0), vec2(0.37, 1.0), vec2(0.0, 1.0));
    fragColor = now * qt_Opacity;
}
