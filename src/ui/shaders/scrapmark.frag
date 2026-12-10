#version 440

// a shape in one colour whose edges stay sharp however narrow it is squeezed
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(binding = 1) uniform sampler2D shape;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec4 ink;
};

void main() {
    vec2 across = dFdx(qt_TexCoord0), down = dFdy(qt_TexCoord0);
    float a = 0.0;
    for (int i = 0; i < 8; ++i)
        a += textureGrad(shape, qt_TexCoord0 + across * ((float(i) + 0.5) / 8.0 - 0.5), across / 8.0, down).a;
    fragColor = ink * a / 8.0 * qt_Opacity;
}
