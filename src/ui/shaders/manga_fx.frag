#version 440
#extension GL_GOOGLE_include_directive : enable
#include "manga.glsl"

// what the pen and the tone sheets put on a panel: focus lines, a screentone that thickens, or a burst
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    // 0 lines rushing in, 1 tone, 2 a jagged burst with lines round it
    float mode;
    float seed;
    vec2 area;
    // lines take these as the clear middle, tone as its empty and full points
    vec2 from;
    vec2 to;
    float pitch;
    vec4 ink;
    vec4 paper;
};

float jag(float a, float n, float deep) {
    float cell = a * n, i = floor(cell), f = fract(cell);
    float one = hash(vec2(mod(i, n), seed)), two = hash(vec2(mod(i + 1.0, n), seed));
    return 1.0 - deep * abs(f * 2.0 - 1.0) * (0.45 + 0.55 * mix(one, two, step(0.5, f)));
}

float rays(vec2 p, float n, float wide) {
    float a = atan(p.y, p.x) / 6.2831853 + 0.5, r = length(p);
    float out_ = 0.0;
    for (int k = 0; k < 2; ++k) {
        float count = n * (1.0 + 0.63 * float(k));
        float cell = a * count + 0.37 * float(k), i = floor(cell), f = fract(cell);
        float pick = hash(vec2(mod(i, count), seed + 7.0 * float(k)));
        float begins = 1.0 + 0.9 * hash(vec2(mod(i, count), seed + 3.0 + float(k)));
        float thick = wide * (0.25 + 0.75 * pick) * clamp((r - begins) * 1.1, 0.0, 1.0);
        float across = abs(f - 0.5) * r * 6.2831853 / count;
        float soft = fwidth(r) * 1.2;
        out_ = max(out_, step(0.22, pick) * (1.0 - smoothstep(thick * r / count * 3.0 - soft, thick * r / count * 3.0 + soft, across)) * step(begins, r));
    }
    return out_;
}

void main() {
    vec2 p = qt_TexCoord0 * area;
    if (mode < 0.5) {
        vec2 q = (p - from) / to;
        fragColor = ink * rays(q, 130.0, 0.9) * qt_Opacity;
    } else if (mode < 1.5) {
        vec2 way = to - from;
        float k = clamp(dot(p - from, way) / dot(way, way), 0.0, 1.0);
        vec2 g = vec2(p.x + p.y, p.x - p.y) * 0.70710678 / pitch;
        float d = length(fract(g) - 0.5) * pitch;
        fragColor = ink * solid(k * pitch * 0.76 - d) * step(0.001, k) * qt_Opacity;
    } else {
        vec2 q = (p - from) / to;
        float a = atan(q.y, q.x) / 6.2831853 + 0.5, r = length(q);
        float outer = jag(a, 22.0, 0.34), inner = outer - 0.075;
        vec4 all = vec4(0.0);
        float lines = rays(q * 0.82, 150.0, 1.0);
        all = ink * lines;
        float shade = solid((outer * 1.07 - r) * to.y);
        all = mix(all, ink, shade);
        all = mix(all, paper, solid((outer - r) * to.y));
        all = mix(all, ink, solid((inner - r) * to.y) * (1.0 - solid((inner - 0.028 - r) * to.y)));
        fragColor = all * qt_Opacity;
    }
}
