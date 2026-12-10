#version 440

// a layer that opens as a circle around one point, its edge torn like wet paper
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(binding = 1) uniform sampler2D source;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    // how far it has opened, in heights
    float reach;
    float wide;
    vec2 from;
};

float ragged(float x) {
    float i = floor(x), f = fract(x);
    return mix(fract(sin(i * 127.1) * 43758.5), fract(sin((i + 1.0) * 127.1) * 43758.5), f * f * (3.0 - 2.0 * f));
}

void main() {
    vec2 p = (qt_TexCoord0 - from) * vec2(wide, 1.0);
    float turn = atan(p.y, p.x) / 6.2831853 + 0.5;
    float edge = reach * (1.0 + 0.05 * (ragged(mod(turn * 34.0, 34.0)) - 0.5) + 0.02 * (ragged(turn * 170.0) - 0.5));
    fragColor = texture(source, qt_TexCoord0) * smoothstep(0.0, 0.012, edge - length(p)) * qt_Opacity;
}
