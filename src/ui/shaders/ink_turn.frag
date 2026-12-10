#version 440

// a turn frame holds ink in red and what is left of the old page in green
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(binding = 1) uniform sampler2D old;
layout(binding = 2) uniform sampler2D frames;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float at;
    // 1 going back, from the left
    float back;
    // edge is the share of the width that lies left of the page
    float edge;
    vec4 ink;
};

// four samples smooth the steps on large screens; full tone in the frames is 248 of 255
vec4 frame(float i, vec2 q) {
    const vec2 near[4] = vec2[](vec2(-1.6, -0.45), vec2(-0.55, 0.55), vec2(0.55, -0.55), vec2(1.6, 0.45));
    vec4 sum = vec4(0.0);
    for (int n = 0; n < 4; n++) {
        vec2 p = clamp(q + near[n] / vec2(720.0, 450.0), vec2(0.001), vec2(0.999));
        sum += texture(frames, (vec2(mod(i, 5.0), floor(i / 5.0)) + p) / vec2(5.0, 4.0));
    }
    return smoothstep(0.30, 0.70, sum * 0.2575);
}

void main() {
    vec2 q = vec2(mix(qt_TexCoord0.x, 1.0 - qt_TexCoord0.x, back), qt_TexCoord0.y);
    vec4 f = frame(min(19.0, floor(at * 20.0)), q);
    float x = (qt_TexCoord0.x - edge) / (1.0 - edge);
    vec4 page = texture(old, vec2(max(x, 0.0), qt_TexCoord0.y)) * step(0.0, x) * f.g;
    fragColor = (page * (1.0 - f.r) + ink * f.r) * qt_Opacity;
}
