#version 440
#extension GL_GOOGLE_include_directive : enable
#include "noise.glsl"

// a card as fresh ink under running water; coming back it is painted again, stroke by stroke
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(binding = 1) uniform sampler2D pic;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    // 0 there, 1 gone
    float k;
    float back;
    // how much longer this is than the card, for what runs down below it
    float below;
    float night;
};

vec4 card(vec2 u) {
    return u.x < 0.0 || u.x > 1.0 || u.y < 0.0 || u.y > 1.0 ? vec4(0.0) : texture(pic, u);
}
vec3 asInk(vec4 c) {
    float L = dot(c.rgb, vec3(0.2126, 0.7152, 0.0722));
    return mix(vec3(0.07, 0.072, 0.09), vec3(0.62, 0.6, 0.58), clamp(L * 1.15 - 0.05, 0.0, 1.0)) * mix(1.0, 1.5, night) * c.a;
}

void main() {
    vec2 u = vec2(qt_TexCoord0.x, qt_TexCoord0.y * below);
    if (back < 0.5) {
        float run = noise(vec2(u.x * 13.0, 3.0)) * 0.6 + noise(vec2(u.x * 47.0, 9.0)) * 0.4;
        float front = k * 1.75 - 0.3 - (run - 0.5) * 0.42 - (noise(u * vec2(9.0, 7.0)) - 0.5) * 0.12;
        float wet = smoothstep(0.07, -0.07, u.y - front);
        float age = max(front - u.y, 0.0) + wet * 0.02;
        float slide = wet * (0.04 + run * run * 0.55) * smoothstep(0.0, 1.0, k * 1.4);
        vec2 at = vec2(u.x + (noise(vec2(u.x * 30.0, u.y * 6.0 - k * 5.0)) - 0.5) * 0.05 * wet, u.y - slide * run * 1.4);
        vec4 c = card(at);
        vec4 smear = c;
        for (int i = 1; i <= 5; i++) smear += card(at - vec2(0.0, slide * 0.14 * float(i)));
        smear /= 6.0;
        vec4 washed = mix(c, smear, wet);
        washed.rgb = mix(washed.rgb, asInk(washed), smoothstep(0.0, 0.22, age) * wet);
        float thin = 1.0 - wet * smoothstep(0.05, 0.62, age + (noise(u * vec2(21.0, 5.0)) - 0.5) * 0.3 + k * k * 0.45);
        washed *= thin * (1.0 - smoothstep(0.82, 1.0, k));
        float lip = smoothstep(0.035, 0.0, abs(u.y - front)) * step(0.01, k) * (1.0 - smoothstep(0.6, 0.9, k));
        washed.rgb += vec3(0.55, 0.6, 0.66) * lip * washed.a * 0.6;
        fragColor = washed * qt_Opacity;
    } else {
        float p = 1.0 - k;
        float slope = u.y + (u.x - 0.5) * 0.12 + (noise(u * vec2(5.0, 17.0)) - 0.5) * 0.07;
        float n = clamp(floor(slope * 6.0), 0.0, 5.0);
        float along = mod(n, 2.0) < 0.5 ? u.x : 1.0 - u.x;
        float hairs = noise(vec2(u.y * 190.0, n * 7.0)) * 0.22;
        float tip = (p - n * 0.1) / 0.34 * 1.3 - along - hairs;
        float laid = smoothstep(0.0, 0.05, tip);
        float colour = smoothstep(0.15, 0.85, tip + (noise(u * 8.0) - 0.5) * 0.5 + (p - 0.8) * 3.0);
        vec4 c = card(u);
        c.rgb = mix(asInk(c), c.rgb, clamp(colour, 0.0, 1.0));
        fragColor = c * max(laid, smoothstep(0.92, 1.0, p)) * qt_Opacity;
    }
}
