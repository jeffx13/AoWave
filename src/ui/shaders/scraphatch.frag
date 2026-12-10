#version 440

// pencil strokes that run over the place of a picture on its way
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float t;
    vec2 size;
    vec4 ink;
};

void main() {
    vec2 p = qt_TexCoord0 * size;
    float across = dot(p, vec2(0.848, -0.53)), one = max(fwidth(across), 0.001);
    float d = abs(mod(across, 7.0) - 3.5) - 0.6;
    float line = clamp(0.5 - d / one, 0.0, 1.0);
    float along = dot(p, vec2(0.927, 0.375)) / dot(size, vec2(0.927, 0.375));
    float band = max(0.0, 1.0 - abs(along - t * 2.2 + 0.6) / 0.61);
    float edge = smoothstep(0.0, 5.0, min(min(p.x, size.x - p.x), min(p.y, size.y - p.y)));
    fragColor = ink * line * band * edge * qt_Opacity;
}
