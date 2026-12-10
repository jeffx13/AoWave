#version 440
#extension GL_GOOGLE_include_directive : enable
#include "stage.glsl"

layout(location = 1) flat in vec4 z;

// a round drop with an ink rim, a leaf (kind above .1) or a petal (above .5)
void main() {
    vec2 p = v;
    float c = cos(z.x), s = sin(z.x);
    p = vec2(c * p.x + s * p.y, c * p.y - s * p.x);
    float e = 2.4 / z.w, d;
    if (z.y > 0.5) {
        p.y *= 1.5;
        d = length(p * vec2(1.0, 1.15 + 0.5 * p.x)) - 0.86 + 0.22 * smoothstep(0.35, 0.0, abs(p.y)) * step(0.6, p.x);
    } else if (z.y > 0.1) {
        p.y /= 0.30 + 0.50 * smoothstep(-1.0, 0.45, p.x);
        d = length(p) - 0.90 + 0.05 * sin(5.0 * atan(p.y, p.x) + z.x * 17.0);
    } else {
        d = length(p) - 0.94;
    }
    float a = smoothstep(e, -e, d), r = smoothstep(-e * 1.7, -e * 0.7, d) * smoothstep(3.5, 7.0, z.w);
    a *= z.z;
    o = vec4(mix(fill, rim, r * 0.85) * a, a);
}
