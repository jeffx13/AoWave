#version 440
#extension GL_GOOGLE_include_directive : enable
#include "wave.glsl"

// a card drawn down by a whirlpool: it is wound round its middle, tighter inside, and gets wet
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(binding = 1) uniform sampler2D source;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float k;
    vec2 area;
    vec2 card;
};

void main() {
    vec2 p = (qt_TexCoord0 - 0.5) * area;
    float reach = length(card) * 0.5, r = length(p) / reach, a = atan(p.y, p.x);
    float pull = k * k, shrink = 1.0 - pull * 0.97;
    float open = smoothstep(0.0, 0.30, k) * (1.0 - smoothstep(0.78, 1.0, k)), rim = 0.98 * open + 0.02;
    float swirl = a + 5.5 / (0.35 + r) + k * 9.0, arms = sin(swirl * 3.0 + noise(vec2(a * 2.0, r * 6.0)) * 2.2);
    float line = smoothstep(0.45, 0.95, arms), foam = smoothstep(0.86, 1.0, arms + 0.25 * noise(p / reach * 14.0));
    vec3 water = mix(vec3(0.071, 0.188, 0.337), vec3(0.20, 0.46, 0.62), smoothstep(0.1, 1.0, r));
    water = mix(water, vec3(0.56, 0.76, 0.82), line * 0.55);
    water = mix(water, vec3(0.985, 0.955, 0.885), max(foam * smoothstep(0.35, 0.9, r), smoothstep(0.90, 0.97, r / max(rim, 0.01)) * (0.6 + 0.4 * noise(vec2(a * 9.0, k * 6.0)))));
    float pool = (1.0 - smoothstep(rim * 0.97, rim, r + 0.05 * (noise(vec2(a * 5.0 + 3.0, k * 4.0)) - 0.5))) * step(0.03, open);
    vec4 o = vec4(water, 1.0) * pool * smoothstep(0.0, 0.18, open);

    float turn = pull * (9.0 * exp(-r * 1.8 / max(shrink, 0.05)) + 5.0);
    vec2 q = mat2(cos(turn), -sin(turn), sin(turn), cos(turn)) * p / shrink;
    vec2 u = q / card + 0.5;
    if (u.x > 0.0 && u.x < 1.0 && u.y > 0.0 && u.y < 1.0 && k < 0.985) {
        vec4 c = texture(source, u);
        c.rgb = mix(c.rgb, vec3(0.12, 0.30, 0.46) * c.a, smoothstep(0.25, 1.0, k) * 0.75);
        o = mix(o, c, c.a);
    }
    fragColor = o * qt_Opacity;
}
