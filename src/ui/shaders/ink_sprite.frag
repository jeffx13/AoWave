#version 440
#extension GL_GOOGLE_include_directive : enable
#include "noise.glsl"

// a painted creature: its picture's light between ink and paper, or its darkness alone as ink
// it comes up as ink comes up in wet paper, and its far end can swim
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(binding = 1) uniform sampler2D pic;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    // 0 nothing yet, 1 all there
    float appear;
    // 0 ink alone, 1 a body with paper in its lights
    float solid;
    float wave;
    float phase;
    // waves is how many stand in it; head 1 holds the left end still, -1 the right
    float waves;
    float head;
    vec2 origin;
    vec4 box;
    vec4 ink;
    vec4 paper;
};

void main() {
    vec2 u = qt_TexCoord0;
    float back = head > 0.0 ? u.x : 1.0 - u.x;
    u.y += sin(u.x * waves * 6.2832 - phase) * wave * smoothstep(0.05, 0.9, back);
    if (u.y < 0.0 || u.y > 1.0) discard;
    vec4 t = texture(pic, box.xy + u * box.zw);
    float L = t.a > 0.004 ? t.r / t.a : 1.0, A = t.a;
    float grain = noise(u * 22.0) * 0.55 + noise(u * 71.0) * 0.3 + noise(u * 190.0) * 0.15;
    float run = appear * 2.3 - length(u - origin) - grain * 0.8;
    float wet = smoothstep(0.0, 0.14, run), rim = wet * smoothstep(0.5, 0.1, run);
    vec4 colour = mix(vec4(ink.rgb, clamp((1.0 - L) * (1.0 + rim), 0.0, 1.0)), vec4(mix(ink.rgb, paper.rgb, clamp(L * (1.0 - rim * 0.5), 0.0, 1.0)), 1.0), solid);
    float a = colour.a * A * wet * ink.a;
    fragColor = vec4(colour.rgb * a, a) * qt_Opacity;
}
