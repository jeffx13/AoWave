#version 440

// a finished show's own sticker: its cover, filling the window of a scalloped card, under a varnish
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
// in die, alpha is the outline and red where the cover goes
layout(binding = 1) uniform sampler2D die;
layout(binding = 2) uniform sampler2D cover;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    // there is 1 where there is a cover, crop the part of it that fills the window
    vec2 crop;
    float there;
};

void main() {
    vec4 d = texture(die, qt_TexCoord0);
    float inner = d.a > 0.0 ? clamp(d.r / d.a, 0.0, 1.0) : 0.0;
    vec3 paper = vec3(0.98, 0.968, 0.94);
    vec2 in_ = (qt_TexCoord0 - vec2(0.073, 0.053)) / vec2(0.854, 0.894);
    vec3 picture = there > 0.5 ? texture(cover, (clamp(in_, 0.0, 1.0) - 0.5) * crop + 0.5).rgb : vec3(0.82, 0.76, 0.66);
    vec3 c = mix(paper, picture, inner);
    float u = (qt_TexCoord0.x + qt_TexCoord0.y) * 0.5;
    c += (1.0 - c) * (exp(-pow((u - 0.27) / 0.085, 2.0)) * 0.2 + exp(-pow((u - 0.39) / 0.022, 2.0)) * 0.13);
    c *= 1.0 - clamp((u - 0.6) / 0.4, 0.0, 1.0) * 0.13;
    fragColor = vec4(c, 1.0) * d.a * qt_Opacity;
}
