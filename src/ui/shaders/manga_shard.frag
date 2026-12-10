#version 440
#extension GL_GOOGLE_include_directive : enable
#include "manga.glsl"

// one broken piece of a printed panel, torn at its edges
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(binding = 1) uniform sampler2D source;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float reach;
    // at and area place the piece, in the panel's own units
    vec2 at;
    vec2 area;
    vec2 a;
    vec2 b;
    vec2 c;
    vec2 d;
    vec2 poke;
    // src is left, top, width and height of what the picture covers
    vec4 src;
};

void main() {
    vec2 p = at + qt_TexCoord0 * area;
    // both neighbours bend the edge alike, so the tear leaves no gap
    vec2 q = p + (vec2(noise(p / 11.0), noise(p / 11.0 + 31.0)) - 0.5) * 9.0 + (vec2(noise(p / 3.0), noise(p / 3.0 + 7.0)) - 0.5) * 2.4;
    float far = min(min(within(q, a, b), within(q, b, c)), min(within(q, c, d), within(q, d, a)));
    float inside = solid(far + 0.55);
    vec2 uv = (p - src.xy) / src.zw;
    vec4 all = texture(source, uv);
    float hit = length(p - poke);
    if (hit < reach) {
        float wide = mix(2.1, 0.5, clamp(hit / max(reach, 1.0), 0.0, 1.0));
        float line = 1.0 - smoothstep(wide - 0.5, wide + 0.5, far);
        float glint = (1.0 - smoothstep(wide + 1.2, wide + 2.2, far)) * (1.0 - line);
        all.rgb = mix(all.rgb, vec3(1.0) * all.a, glint * 0.7);
        all.rgb = mix(all.rgb, vec3(0.106, 0.09, 0.094) * all.a, line);
    }
    fragColor = all * inside * qt_Opacity;
}
