#version 440
#extension GL_GOOGLE_include_directive : enable
#include "stage.glsl"

// q is how bright, turn which of the strokes
float limb(vec2 p, vec2 a, vec2 b) {
    vec2 d = b - a;
    return length(p - a - d * clamp(dot(p - a, d) / dot(d, d), 0.0, 1.0));
}

void main() {
    vec2 a = vec2(0.5, 0.0);
    float d = 9.0, s = turn * 17.0;
    for (int i = 0; i < 6; ++i) {
        vec2 b = vec2(clamp(a.x + (hash(vec2(i, s)) - 0.5) * 0.42, 0.1, 0.9), a.y + 1.0 / 6.0);
        d = min(d, limb(v, a, b) + float(i) * 0.0018);
        if (i == 2 || i == 3) d = min(d, limb(v, b, b + vec2((hash(vec2(i, s + 5.0)) - 0.5) * 0.7, 0.20)) + 0.007);
        a = b;
    }
    float core = smoothstep(0.020, 0.012, d), edge = smoothstep(0.036, 0.028, d), haze = exp(-d * 16.0) * 0.4;
    vec4 c = vec4(mix(vec3(0.05, 0.08, 0.15), vec3(1.0, 0.86, 0.42), core), edge);
    o = out_(mix(vec4(1.0, 0.92, 0.70, haze), c, c.a) * vec4(1.0, 1.0, 1.0, q));
}
