#version 440

// a line drawn with a crayon, and over its first share the thicker one of what is done
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(binding = 1) uniform sampler2D source;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float share;
    vec2 size;
    // lap is each line picture's length and tall its height, under then over
    vec2 lap;
    vec2 tall;
    vec4 under;
    vec4 over;
};

float stroke(vec2 p, float length_, float high, vec2 dx, vec2 dy) {
    float v = (p.y - size.y * 0.5) / high + 0.5;
    if (v < 0.0 || v > 1.0) return 0.0;
    // there and back, so that a long line has no seam
    float u = abs(mod(p.x / length_, 2.0) - 1.0);
    vec2 k = vec2(1.0 / length_, 1.0 / high);
    return textureGrad(source, vec2(1.0 - u, v), dx * k, dy * k).a;
}

void main() {
    vec2 p = qt_TexCoord0 * size, dx = dFdx(p), dy = dFdy(p);
    vec4 a = under * stroke(p, lap.x, tall.x, dx, dy);
    float done = clamp((share * size.x - p.x) / max(fwidth(p.x), 0.001) + 0.5, 0.0, 1.0) * step(0.0001, share);
    vec4 b = over * stroke(p, lap.y, tall.y, dx, dy) * done;
    fragColor = (a * (1.0 - b.a) + b) * qt_Opacity;
}
