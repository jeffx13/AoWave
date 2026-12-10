#version 440
#extension GL_GOOGLE_include_directive : enable
#define VERTEX
#include "stage.glsl"

layout(location = 0) out vec2 v;

void main() {
    vec2 a = vec2(gl_VertexIndex & 1, gl_VertexIndex >> 1);
    v = view.xy + a * view.zw;
    vec2 p = (at.xy + a * at.zw) / size * 2.0 - 1.0;
    gl_Position = vec4(p.x, -p.y, 0.0, 1.0);
}
