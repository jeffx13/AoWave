#version 440
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(binding = 1) uniform sampler2D source;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float beat;
    float reach;
    float bird;
    vec2 body;
    vec2 area;
    vec4 tone;
};
void main() {
    vec4 c = texture(source, qt_TexCoord0);
    fragColor = vec4(mix(c.rgb, tone.rgb * c.a, tone.a), c.a) * qt_Opacity;
}
