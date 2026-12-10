#version 440
#extension GL_GOOGLE_include_directive : enable
#include "stage.glsl"

void main() {
    vec4 s = stream(v);
    s.a *= eat(v);
    o = out_(s);
}
