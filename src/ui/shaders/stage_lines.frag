#version 440
#extension GL_GOOGLE_include_directive : enable
#include "stage.glsl"

// box is the end oval, line count over 2 pi, and how many ovals out the lines are full
void main() {
    vec2 p = (v * px - spot) / box.xy;
    float n = floor(box.z * 6.28319 + 0.5), r = length(p), T = mod(floor(t * 8.0), 3.0);
    float A = atan(p.y, p.x) * box.z + hash(vec2(T, 3.0)) * 9.0;
    float i = mod(floor(A), n), f = abs(fract(A) - 0.5), h = hash(vec2(i, T + 1.0));
    float w = (0.05 + 0.36 * h * h) * smoothstep(1.0 + 1.1 * hash(vec2(i, T + 7.0)), box.w, r);
    vec3 c = mix(c1, c2, step(0.62, hash(vec2(i, T + 2.0))));
    o = plate(vec4(c, smoothstep(w + 0.05, w - 0.03, f) * step(0.002, w)), v);
}
