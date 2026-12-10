#version 440
#extension GL_GOOGLE_include_directive : enable
#include "stage.glsl"

void main() {
    vec2 q = v + vec2(sin(v.y * 40.0 + t * 1.1) * 0.003, sin(v.x * 26.0 + t * 0.8) * 0.006);
    vec4 s = vec4(texture(pic, q).rgb, 1.0);
    float g = noise(vec2(v.x * 90.0 + t * 0.4, v.y * 46.0 - t * 0.25));
    s.rgb += smoothstep(0.80, 0.93, g) * 0.16 * (1.0 - v.y);
    o = plate(s, v);
}
