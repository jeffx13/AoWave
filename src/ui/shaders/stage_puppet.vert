#version 440
#extension GL_GOOGLE_include_directive : enable
#define VERTEX
#include "stage.glsl"

layout(location = 0) out vec2 v;
// each pose's grid under the last one's, x and y in 12000ths, moved up by one
layout(binding = 3) uniform sampler2D pose;

vec2 corner(ivec2 at) { return texelFetch(pose, at, 0).rg * (65535.0 / 12000.0) - 1.0; }

void main() {
    int n = int(grid.x) + 1, m = int(grid.y) + 1;
    ivec2 a = ivec2(gl_VertexIndex % n, gl_VertexIndex / n);
    float f = q * (grid.z - 1.0);
    int i = int(floor(f)), j = min(i + 1, int(grid.z) - 1);
    vec2 z = mix(corner(ivec2(a.x, a.y + i * m)), corner(ivec2(a.x, a.y + j * m)), fract(f));
    v = vec2(a) / grid.xy;
    z.y -= grid.w;
    if (turn > 0.0) z.x = 1.0 - z.x;
    vec2 p = (place.xy + z * place.zw) / size * 2.0 - 1.0;
    gl_Position = vec4(p.x, -p.y, 0.0, 1.0);
}
