#version 440
#extension GL_GOOGLE_include_directive : enable
#include "wave.glsl"

// a painted screen of six leaves that stand at an angle, with gold edges and its shadow on the paper
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(binding = 1) uniform sampler2D source;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float open;
    float dim;
    float bend;
    float force;
    float unit;
    vec2 area;
};

const float N = 6.0;

void main() {
    vec2 p = qt_TexCoord0 * area;
    float side = 20.0 * unit, w = (area.x - 2.0 * side) * mix(0.30, 1.0, open) / N, x = p.x - side;
    float at = clamp(x / w, 0.0, N - 0.0001), i = floor(at), u = at - i;
    bool odd = mod(i, 2.0) > 0.5;
    // near_ is 1 at the hinge that stands nearer
    float near_ = odd ? 1.0 - u : u, d0 = (at / N - bend) * 3.4;
    float swing = 1.0 + 0.95 * force * exp(-d0 * d0), amp = mix(34.0, 8.5, open) * unit * swing;
    float top = 9.0 * unit + amp * near_, tall = (area.y - 42.0 * unit) * (1.0 + near_ * mix(0.12, 0.028, open) * swing);
    float v = (p.y - top) / tall, y = p.y - top;

    float k = 1.0 + mix(0.5, 0.10, open) * swing, s = odd ? u / mix(k, 1.0, u) * 1.0 : u * k / mix(1.0, k, u);
    // bare gold leaf until something is painted on it
    vec4 painted = texture(source, vec2((i + clamp(s, 0.004, 0.996)) / N, clamp(v, 0.0, 1.0)));
    vec3 c = painted.rgb + vec3(0.80, 0.64, 0.33) * (1.0 - painted.a);

    float far_ = odd ? 1.0 - u : u, deep = far_ * w / unit;
    float light = odd ? mix(0.50, 0.84, open) : mix(1.12, 1.02, open);
    light *= 1.0 - (odd ? 0.20 : 0.26) * exp(-deep / 26.0);
    light += 0.07 * exp(-(1.0 - far_) * w / unit / 12.0);
    c *= light;

    float edge = min(y, tall - y) / unit, thread = noise(p / unit * vec2(0.9, 2.6)) * 0.16;
    vec2 g = p / unit * 0.42;
    float woven = smoothstep(0.25, 0.75, abs(sin(g.x + g.y) * sin(g.x - g.y)));
    float glint = exp(-pow((at / N - open * 1.5 + 0.12) * 7.0, 2.0)) * (1.0 - open) * 1.6 + 0.35 * force * exp(-d0 * d0 * 2.0);
    vec3 gold = mix(vec3(0.62, 0.43, 0.13), vec3(0.88, 0.70, 0.32), 0.45 + 0.35 * woven + thread) * (odd ? 0.88 : 1.06) + glint * vec3(0.55, 0.45, 0.25);
    float band = 1.0 - smoothstep(6.4, 7.2, edge), line = smoothstep(6.0, 6.8, edge) * (1.0 - smoothstep(8.0, 8.8, edge));
    c = mix(c, gold, band);
    c = mix(c, vec3(0.07, 0.10, 0.17), line * 0.8);

    float hinge = min(u, 1.0 - u) * w / unit, last = min(x, N * w - x) / unit;
    c = mix(vec3(0.08, 0.13, 0.22), c, smoothstep(1.3, 2.2, hinge));
    c = mix(vec3(0.08, 0.13, 0.22), c, smoothstep(2.4, 3.2, last));

    float inside = smoothstep(-0.7, 0.3, x / unit) * smoothstep(-0.7, 0.3, (N * w - x) / unit);
    float a = inside * smoothstep(-0.6, 0.4, y / unit) * smoothstep(-0.6, 0.4, (tall - y) / unit);
    float under = (y - tall) / unit, beside = max(0.0, max(-x, x - N * w)) / unit;
    float shade = under > -4.0 ? 0.42 * exp(-max(0.0, under) / 7.5) * exp(-beside / 5.0) : 0.22 * exp(-beside / 5.0) * step(0.0, y);
    c *= mix(1.0, 0.86, dim);
    vec4 leaf = vec4(c, 1.0) * a;
    fragColor = (leaf + vec4(vec3(0.05, 0.05, 0.09), 1.0) * shade * (1.0 - leaf.a)) * qt_Opacity;
}
