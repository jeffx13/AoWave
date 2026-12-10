#version 440

// a printed picture as the pencil would have it: only its lines, in one colour, on no paper
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(binding = 1) uniform sampler2D source;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec4 ink;
};

void main() {
    vec4 seen = texture(source, qt_TexCoord0);
    float line = smoothstep(0.08, 0.7, seen.a * 0.93 - dot(seen.rgb, vec3(0.2126, 0.7152, 0.0722)));
    fragColor = vec4(ink.rgb, 1.0) * line * qt_Opacity;
}
