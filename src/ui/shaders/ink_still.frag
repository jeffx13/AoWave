#version 440

// a picture's shape in one colour, or in its own, as far as it has been painted
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(binding = 1) uniform sampler2D shape;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec4 ink;
    // ends is the part painted, as left, top, right, bottom
    vec4 ends;
    // 1 keeps the picture's own colours
    float own;
};

void main() {
    vec4 c = texture(shape, qt_TexCoord0);
    vec2 in0 = smoothstep(ends.xy - 0.012, ends.xy, qt_TexCoord0), in1 = smoothstep(ends.zw + 0.012, ends.zw, qt_TexCoord0);
    fragColor = mix(ink * c.a, c, own) * in0.x * in0.y * in1.x * in1.y * qt_Opacity;
}
