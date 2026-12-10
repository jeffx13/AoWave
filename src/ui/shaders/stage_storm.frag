#version 440
#extension GL_GOOGLE_include_directive : enable
#include "stage.glsl"

// the lightning is in the picture, dimmed until flash lights it and all around it
void main() {
    vec4 s = stream(v);
    s.rgb = mix(s.rgb, s.rgb * vec3(0.36, 0.42, 0.55), texture(flow, v).b * (1.0 - flash));
    s.rgb += flash * 0.16;
    o = plate(s, v);
}
