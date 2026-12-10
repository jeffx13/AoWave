#version 440
#extension GL_GOOGLE_include_directive : enable
#include "manga.glsl"

// a piece of paper cut with four or five snips, ruled round in ink
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float rim;
    // area includes a point of room at every side
    vec2 area;
    vec2 a;
    vec2 b;
    vec2 c;
    vec2 d;
    vec2 e;
    vec4 fill;
    vec4 edge;
};

void main() {
    vec2 p = qt_TexCoord0 * (area + 4.0) - 2.0;
    float far = min(min(min(within(p, a, b), within(p, b, c)), min(within(p, c, d), within(p, d, e))), within(p, e, a));
    fragColor = mix(edge, fill, rim > 0.0 ? solid(far - rim) : 1.0) * solid(far) * qt_Opacity;
}
