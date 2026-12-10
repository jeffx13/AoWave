#version 440
#extension GL_GOOGLE_include_directive : enable
#include "manga.glsl"

// a jagged star, each of its rays as long as chance has it
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float rays;
    float deep;
    float uneven;
    float seed;
    float rim;
    vec2 area;
    vec4 fill;
    vec4 edge;
};

vec2 corner(float i) {
    float m = mod(i, rays * 2.0), turn = i / rays * 3.14159265 - 1.5707963;
    float far = mod(m, 2.0) > 0.5 ? deep : 1.0 - uneven * hash(vec2(m, seed));
    return vec2(cos(turn), sin(turn)) * far;
}

float star(vec2 p, vec2 half_) {
    vec2 q = p / half_;
    float i = floor((atan(q.y, q.x) + 1.5707963) / 3.14159265 * rays);
    return within(p, corner(i) * half_, corner(i + 1.0) * half_);
}

void main() {
    vec2 p = (qt_TexCoord0 - 0.5) * area;
    vec4 inner = rim > 0.0 ? mix(edge, fill, solid(star(p, area * 0.5 - rim))) : fill;
    fragColor = inner * solid(star(p, area * 0.5)) * qt_Opacity;
}
