#version 440
#extension GL_GOOGLE_include_directive : enable
#include "stage.glsl"

void main() {
    vec4 s = stream(v);
    // without a glow the blue is only foam, which no lamp lights
    float L = glow > 0.0 ? texture(flow, v).b : 0.0, fl = 0.80 + 0.20 * sin(t * 4.3 + noise(vec2(t * 1.9, floor(v.x * 7.0))) * 7.0);
    s.rgb *= mix(vec3(1.0), vec3(0.36, 0.46, 0.70) + L * 0.85, dark);
    s.rgb += L * vec3(0.40, 0.25, 0.08) * fl * (glow + dark * 0.7);
    o = plate(s, v);
}
