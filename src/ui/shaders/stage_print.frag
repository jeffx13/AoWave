#version 440
#extension GL_GOOGLE_include_directive : enable
#include "stage.glsl"

// c1 lights the sky, c2 land and sea, dark is the night, flash the lightning
void main() {
    vec4 s = stream(v);
    float y = clamp((v.y - view.y) / view.w, 0.0, 1.0), L = dot(s.rgb, vec3(0.299, 0.587, 0.114));
    vec3 day = s.rgb * mix(c1, c2, smoothstep(0.15, 0.85, y));
    vec3 night = mix(vec3(0.030, 0.070, 0.150), vec3(0.42, 0.56, 0.72), pow(L, 1.35)) * (0.72 + 0.45 * s.rgb / max(L, 0.12));
    s.rgb = mix(day, night * mix(vec3(1.0), mix(c1, c2, y), 0.35), dark) + flash * 0.22;
    o = plate(s, v);
}
