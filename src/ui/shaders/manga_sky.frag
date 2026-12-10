#version 440
#extension GL_GOOGLE_include_directive : enable
#include "manga.glsl"

// weather as a mangaka draws it, in strokes, rings and tone
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    // 0 rain, 1 snow, 2 fog
    float mode;
    float time;
    vec2 area;
    vec4 ink;
    vec4 paper;
};

float streaks(vec2 p, float lane, float speed, float len, float wide, float seed) {
    vec2 q = vec2(p.x + p.y * 0.32, p.y);
    float i = floor(q.x / lane), f = q.x - i * lane;
    float pick = hash(vec2(mod(i, 97.0), seed));
    float run = fract((q.y - time * speed * (0.75 + 0.5 * pick)) / len + pick * 7.0);
    float on = step(0.62, run) * smoothstep(0.62, 0.98, run);
    float x = lane * (0.25 + 0.5 * hash(vec2(mod(i, 97.0), seed + 1.0)));
    return on * solid(wide * on - abs(f - x));
}

vec4 flakes(vec2 p, float cell, float speed, float big, float seed) {
    vec2 q = vec2(p.x + 14.0 * sin(p.y / 60.0 + time * 1.3 + seed), p.y - time * speed);
    vec2 i = floor(q / cell), f = q - i * cell;
    vec2 at = vec2(hash(i + seed), hash(i + seed + 19.0)) * (cell - 2.0 * big - 4.0) + big + 2.0;
    float r = big * (0.55 + 0.45 * hash(i + seed + 5.0));
    float d = length(f - at);
    float there = step(0.45, hash(i + seed + 11.0));
    float ring = solid(r + 1.5 - d), core = solid(r - d);
    return (ink * ring * (1.0 - core) + paper * core) * there;
}

void main() {
    vec2 p = qt_TexCoord0 * area;
    vec4 all = vec4(0.0);
    if (mode < 0.5) {
        float s = max(streaks(p, 23.0, 900.0, 190.0, 1.1, 3.0), streaks(p + 7.0, 61.0, 1300.0, 320.0, 1.8, 9.0));
        all = ink * s * 0.85;
    } else if (mode < 1.5) {
        vec4 near = flakes(p, 66.0, 46.0, 5.5, 3.0), far = flakes(p, 37.0, 27.0, 2.8, 41.0);
        all = near + far * (1.0 - near.a);
    } else {
        float k = smoothstep(0.1, 1.0, qt_TexCoord0.y) * (0.75 + 0.45 * noise(vec2(p.x / 120.0 - time * 0.35, p.y / 60.0)));
        vec2 g = vec2(p.x + p.y, p.x - p.y) * 0.70710678 / 7.0;
        float d = length(fract(g) - 0.5) * 7.0;
        all = ink * solid(k * 3.6 - d) * step(0.04, k) * 0.55;
    }
    fragColor = all * qt_Opacity;
}
