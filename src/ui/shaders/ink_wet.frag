#version 440
#extension GL_GOOGLE_include_directive : enable
#include "noise.glsl"

// in the ink texture r is how much ink lies there, g when it came
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(binding = 1) uniform sampler2D prev;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec2 px;
    float now;
    float count;
    float unit;
    // a0 to ab are the ends of each piece of the stroke
    vec4 a0; vec4 a1; vec4 a2; vec4 a3; vec4 a4; vec4 a5; vec4 a6; vec4 a7; vec4 a8; vec4 a9; vec4 aa; vec4 ab;
    // b0 to bb are half widths, dryness and distance along, below 0 while the brush rests
    vec4 b0; vec4 b1; vec4 b2; vec4 b3; vec4 b4; vec4 b5; vec4 b6; vec4 b7; vec4 b8; vec4 b9; vec4 ba; vec4 bb;
};

float fibres(vec2 p) {
    float one = noise(vec2(p.x * 0.55 + p.y * 0.22, p.y * 0.11 - p.x * 0.04));
    float two = noise(vec2(p.y * 0.48 - p.x * 0.16, p.x * 0.12 + p.y * 0.05) + 40.0);
    return max(one, two) * 0.7 + noise(p * 0.9) * 0.3;
}

void piece(vec2 p, vec4 ends, vec4 how, float grain, inout vec2 ink) {
    vec2 ba_ = ends.zw - ends.xy, pa = p - ends.xy;
    float len = length(ba_), h = clamp(dot(pa, ba_) / max(len * len, 0.001), 0.0, 1.0);
    float dist = length(pa - ba_ * h), r = mix(how.x, how.y, h);
    if (dist > r * 1.5 + 4.0) return;
    float rag = (noise(p * 0.11) - 0.5) * 0.16 + (grain - 0.6) * 0.14;
    float edge = r * (1.0 + rag);
    float cover = smoothstep(edge + 1.1, edge - 1.1, dist);
    if (how.w < 0.0) {
        float pool = smoothstep(edge + 2.0, edge * 0.45, dist);
        ink.r = max(ink.r, cover * 0.96) + pool * how.z;
        ink.r = min(ink.r, 1.6);
        if (cover > 0.05) ink.g = now;
        return;
    }
    vec2 n = len > 0.01 ? vec2(-ba_.y, ba_.x) / len : vec2(0.0, 1.0);
    float across = dot(pa, n) / max(r, 1.0), along = how.w + h * len;
    float hair = noise(vec2(across * 5.0 + 13.0, along * 0.014 / unit)) * 0.62 + noise(vec2(across * 15.0 + 5.0, along * 0.04 / unit)) * 0.38;
    float dry = how.z;
    float left = smoothstep(dry * 0.82 - 0.10, dry * 0.82 + 0.10, hair + (grain - 0.5) * 0.45 - abs(across) * dry * 0.18 + 0.06);
    float body = 0.62 + 0.48 * smoothstep(0.2, 0.75, hair) + 0.12 * smoothstep(0.55, 0.95, abs(across));
    float d = cover * mix(1.0, left, smoothstep(0.02, 0.25, dry)) * body;
    float halo = smoothstep(edge * 1.34 + 2.0, edge - 1.0, dist) * smoothstep(0.42, 0.80, grain) * (1.0 - dry) * 0.30;
    d = max(d, halo);
    if (d > 0.02) {
        if (d >= ink.r * 0.5) ink.g = now;
        ink.r = max(ink.r, d);
    }
}

void main() {
    vec2 p = qt_TexCoord0 * px, dot_ = 1.0 / px;
    vec4 was = texture(prev, qt_TexCoord0);
    vec2 ink = was.rg;
    float grain = fibres(p / unit);
    if (ink.r < 0.55) {
        float reach = 1.0 + 1.6 * hash(p + floor(now * 30.0) * 7.0);
        for (int i = 0; i < 4; i++) {
            float a = float(i) * 1.5708 + grain * 6.0;
            vec4 near = texture(prev, qt_TexCoord0 + vec2(cos(a), sin(a)) * reach * dot_);
            float spread = near.r * 0.60 * smoothstep(0.55, 0.80, grain);
            if (now - near.g < 0.9 && near.r > 0.3 && spread > ink.r) {
                ink.r = mix(ink.r, spread, 0.35);
                ink.g = near.g;
            }
        }
    }
    int n = int(count + 0.5);
    if (n > 0) piece(p, a0, b0, grain, ink);
    if (n > 1) piece(p, a1, b1, grain, ink);
    if (n > 2) piece(p, a2, b2, grain, ink);
    if (n > 3) piece(p, a3, b3, grain, ink);
    if (n > 4) piece(p, a4, b4, grain, ink);
    if (n > 5) piece(p, a5, b5, grain, ink);
    if (n > 6) piece(p, a6, b6, grain, ink);
    if (n > 7) piece(p, a7, b7, grain, ink);
    if (n > 8) piece(p, a8, b8, grain, ink);
    if (n > 9) piece(p, a9, b9, grain, ink);
    if (n > 10) piece(p, aa, ba, grain, ink);
    if (n > 11) piece(p, ab, bb, grain, ink);
    fragColor = vec4(ink, 0.0, 1.0);
}
