#version 440
#extension GL_GOOGLE_include_directive : enable
#include "manga.glsl"

// a picture in colour under pencil lines or dots, and a splash that brings the colour back
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(binding = 1) uniform sampler2D colour;
// in ink, blue is the lines alone
layout(binding = 2) uniform sampler2D ink;
layout(binding = 3) uniform sampler2D splash;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float rim;
    vec2 area;
    vec2 a;
    vec2 b;
    vec2 c;
    vec2 d;
    // part is where the shown crop of the picture begins and how large it is
    vec4 part;
    vec4 edge;
    vec4 still;
    // flood is the splash's x, y and reach, then how light the panel is
    vec4 flood;
    float pitch;
    // 1 where it stands in pencil
    float pencil;
    // how much of the colour is there, over what lies under the panel
    float coloured;
    // nothing but dots, for a show without a picture
    float blank;
};

void main() {
    vec2 p = qt_TexCoord0 * (area + 4.0) - 2.0, uv = part.xy + p / area * part.zw, one = part.zw / area;
    float far = min(min(within(p, a, b), within(p, b, c)), min(within(p, c, d), within(p, d, a)));
    vec2 grid = vec2(p.x + p.y, p.x - p.y) * 0.70710678;

    float inked = max(pencil, blank);
    if (flood.z > 0.0) inked *= 1.0 - texture(splash, (p - flood.xy) / (2.0 * flood.z) + 0.5).a;

    vec4 drawn = still;
    if (inked > 0.0) {
        if (blank < 0.5) {
            vec2 shake = (vec2(noise(p / 23.0), noise(p / 23.0 + 40.0)) - 0.5) * 3.4;
            float s = max(texture(ink, uv + shake * one).b * 0.95, texture(ink, uv - shake.yx * 1.3 * one).b * 0.55);
            drawn = mix(still, vec4(0.247, 0.624, 0.839, 1.0), s * (0.72 + 0.28 * hash(floor(p * 1.5))));
        } else {
            float dot_ = solid(pitch * 0.2932 - length(grid - (floor(grid / pitch) + 0.5) * pitch));
            drawn = mix(still, vec4(0.135, 0.115, 0.125, 1.0), dot_);
        }
    }
    vec4 under = coloured * vec4(texture(colour, uv).rgb, 1.0);
    vec4 all = mix(under, drawn, inked);
    all.rgb *= flood.w;
    fragColor = mix(edge, all, rim > 0.0 ? solid(far - rim) : 1.0) * solid(far) * qt_Opacity;
}
