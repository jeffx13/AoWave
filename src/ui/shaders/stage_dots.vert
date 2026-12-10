#version 440
#extension GL_GOOGLE_include_directive : enable
#define VERTEX
#include "stage.glsl"

// a is middle, size and angle, b is kind and opacity
layout(location = 0) in vec4 a;
layout(location = 1) in vec2 b;
layout(location = 0) out vec2 v;
layout(location = 1) flat out vec4 z;

void main() {
    v = vec2(gl_VertexIndex & 1, gl_VertexIndex >> 1) * 2.0 - 1.0;
    z = vec4(a.w, b, a.z * k);
    vec2 p = (a.xy + v * a.z * 0.5) / size * 2.0 - 1.0;
    gl_Position = vec4(p.x, -p.y, 0.0, 1.0);
}
