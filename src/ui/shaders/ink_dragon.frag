#version 440
#extension GL_GOOGLE_include_directive : enable
#include "noise.glsl"

// ink on paper by day and light on dark by night, soaking in from the head outwards
layout(location = 0) in vec2 at;
layout(location = 1) in vec2 form;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec2 anchor;
    vec2 place;
    float span;
    float aspect;
    float t;
    float yaw;
    float pitch;
    float rise;
    float reveal;
    float night;
    vec4 mist;
};
layout(binding = 1) uniform sampler2D skin;

void main() {
    vec4 c = texture(skin, at);
    // more contrast than in the scroll, or the clouds round the dragon swallow it
    vec3 paint = c.a > 0.004 ? clamp((c.rgb / c.a - 0.5) * 1.18 + 0.5, 0.0, 1.0) : vec3(0.0);
    vec3 dark = night > 0.5 ? vec3(0.035, 0.037, 0.047) : vec3(0.055, 0.058, 0.072);
    vec3 pale = night > 0.5 ? vec3(0.9, 0.885, 0.83) : vec3(0.975, 0.95, 0.9);
    vec3 lit = clamp(paint * (0.72 + 0.56 * form.y + 0.1 * max(form.x, 0.0)), 0.0, 1.0);
    vec3 col = mix(dark, pale, lit);
    col = mix(col, mist.rgb, clamp(-form.x * 0.8, 0.0, 0.5));
    vec2 from = (at - anchor) * vec2(aspect, 1.0);
    float far = length(from) + (noise(at * 9.0) * 0.6 + noise(at * 23.0) * 0.4 - 0.5) * 0.3;
    float a = c.a * (1.0 - smoothstep(reveal - 0.14, reveal, far));
    fragColor = vec4(col * a, a) * qt_Opacity;
}
