#version 440
#extension GL_GOOGLE_include_directive : enable
#include "stage.glsl"

// q is the real phase, 0 new and 0.5 full
void main() {
    vec2 p = (v - 0.5) * 3.0;
    float r = length(p), limb = sqrt(max(0.0, 1.0 - p.y * p.y)), edge = cos(q * 6.28319) * limb;
    float side = q < 0.5 ? p.x - edge : -p.x - edge;
    float lit = smoothstep(-0.05, 0.05, side), disc = smoothstep(1.0, 0.965, r);
    vec3 paper = mix(vec3(0.99, 0.95, 0.82), vec3(0.90, 0.80, 0.60), smoothstep(0.42, 0.62, noise(p * 2.3 + 4.0)) * 0.55);
    vec3 c = mix(vec3(0.20, 0.30, 0.44), paper, lit);
    float halo = exp(-max(0.0, r - 1.0) * 6.0) * 0.30 * smoothstep(1.5, 1.05, r) * smoothstep(0.03, 0.4, 0.5 - abs(q - 0.5));
    float a = max(disc * mix(0.50, 1.0, lit), halo * (1.0 - disc)), ring = smoothstep(0.05, 0.0, abs(r - 0.975)) * lit * 0.35;
    o = out_(vec4(mix(mix(vec3(1.0, 0.93, 0.74), c, disc), vec3(0.10, 0.16, 0.26), ring), a));
}
