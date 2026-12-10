#version 440
#extension GL_GOOGLE_include_directive : enable
#include "stage.glsl"
#include "ink.glsl"

// jig.z coils it as it leaves; lw above 0 shows the left pupil, lw 1 both
void main() {
    const vec2 whole = vec2(1500.0, 1561.0);
    vec2 u = v, q = (v - box.xy) / box.zw;
    u.x += sin(u.y * 8.5 - t * 11.0) * jig.z * 0.055 * smoothstep(0.05, 0.75, u.y);
    u.y += sin(u.x * 9.0 - t * 9.0) * jig.z * 0.018;
    vec2 b = u * whole;
    float whiskers = smoothstep(560.0, 60.0, b.x) * smoothstep(760.0, 300.0, b.y);
    u += vec2(sin(t * 0.9 + b.y * 0.008), cos(t * 0.8 + b.x * 0.009)) * vec2(0.0040, 0.0060) * whiskers;
    u += (vec2(noise(u * 7.0 + t * 0.16), noise(u * 7.0 - t * 0.13 + 4.0)) - 0.5) * 0.006 * smoothstep(0.75, 0.25, textureLod(pic, u, 2.0).r);
    b = u * whole;
    vec4 g = texture(pic, u);
    float L = g.r, M = g.a;
    if (outside(u)) { L = 1.0; M = 0.0; }

    float left = smoothstep(0.015, 0.15, q.x + (noise(q * vec2(5.0, 3.6) + vec2(t * 0.04, 0.0)) - 0.5) * 0.10 + (noise(q * vec2(19.0, 14.0)) - 0.5) * 0.03);
    L = mix(1.0, L, left);
    M *= left;
    const vec2 one = vec2(551.0, 737.0), two = vec2(690.0, 797.0);
    float whites = smoothstep(19.0, 14.0, min(length((b - one) * vec2(1.2, 0.8)), length((b - two) * vec2(1.2, 0.8))));
    L = mix(L, 0.93, whites);
    float dots = min(length((b - one - jam * 9.0) * vec2(1.2, 0.85)), length((b - two - jam * 9.0) * vec2(1.2, 0.85)) + (lw < 0.75 ? 99.0 : 0.0));
    L = mix(L, 0.01, smoothstep(1.2, -1.2, dots - 11.5) * step(0.02, lw));
    o = plate(inked(q, L, M), v);
}
