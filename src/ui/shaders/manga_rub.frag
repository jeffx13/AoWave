#version 440
#extension GL_GOOGLE_include_directive : enable
#include "manga.glsl"

// the ink drawing where the colour is rubbed off, its edge ragged
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
// in ink, red is lines and blacks, green is where dots go
layout(binding = 1) uniform sampler2D ink;
layout(binding = 2) uniform sampler2D rubbed;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float light;
    // 1 where all of it has come free
    float whole;
    float pitch;
    vec2 area;
    vec2 a;
    vec2 b;
    vec2 c;
    vec2 d;
    vec4 part;
};

void main() {
    vec2 p = qt_TexCoord0 * area;
    float far = min(min(within(p, a, b), within(p, b, c)), min(within(p, c, d), within(p, d, a)));
    float worn = texture(rubbed, qt_TexCoord0).a;
    float grain = (noise(p / 7.0) - 0.5) * 0.55 + (noise(p / 2.2) - 0.5) * 0.3 + (noise(vec2(p.x / 34.0 + p.y / 34.0, (p.x - p.y) / 2.5)) - 0.5) * 0.35;
    float open = max(smoothstep(0.34, 0.46, worn + grain * step(0.02, worn)), whole);
    float rim = smoothstep(0.16, 0.3, worn + grain * step(0.02, worn)) * (1.0 - open) * (1.0 - whole);
    vec2 uv = part.xy + p / area * part.zw;
    vec2 grid = vec2(p.x + p.y, p.x - p.y) * 0.70710678;
    vec3 made = texture(ink, uv).rgb;
    float dot_ = solid(pitch * 0.2932 - length(grid - (floor(grid / pitch) + 0.5) * pitch));
    float black = max(made.r, dot_ * made.g * (1.0 - 0.8 * made.r));
    vec3 pic = mix(vec3(0.984, 0.976, 0.953), vec3(0.135, 0.115, 0.125), black) * light;
    vec4 all = vec4(pic, 1.0) * open + vec4(0.106, 0.09, 0.094, 1.0) * rim * step(0.55, noise(p / 1.7));
    fragColor = all * solid(far - 4.0) * qt_Opacity;
}
