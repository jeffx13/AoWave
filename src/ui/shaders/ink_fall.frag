#version 440

// a painted waterfall that runs down behind a shape, over a thin wash of the same ink
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(binding = 1) uniform sampler2D picture;
layout(binding = 2) uniform sampler2D mask;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float beat;
    float at;
    vec2 rim;
    vec4 ink;
    // how far ink has run down over a cover that is held, else below 0
    float held;
};

float strands(float x) {
    float i = floor(x), f = fract(x);
    return mix(fract(sin(i * 127.1) * 43758.5), fract(sin((i + 1.0) * 127.1) * 43758.5), smoothstep(0.1, 0.9, f));
}

float slice(float x, float ends) {
    if (ends <= 0.0) return x;
    if (x < ends) return x / ends * 0.2;
    if (x > 1.0 - ends) return 1.0 - (1.0 - x) / ends * 0.2;
    return mix(0.2, 0.8, (x - ends) / max(1.0 - 2.0 * ends, 0.0001));
}

void main() {
    // the picture is 1.7 times as wide as the frame and 2.3 times as high
    vec2 u = vec2((qt_TexCoord0.x + 0.7 * at) / 1.7, (qt_TexCoord0.y + 1.3 * (1.0 - beat)) / 2.3);
    float shows = smoothstep(0.0, 0.22, beat) * smoothstep(1.0, 0.70, beat) * 0.33;
    float shape = texture(mask, vec2(slice(qt_TexCoord0.x, rim.x), slice(qt_TexCoord0.y, rim.y))).a;
    float wash = 0.08 + 0.92 * texture(picture, u).a * shows;
    if (held >= 0.0) {
        float x = qt_TexCoord0.x, reach = 0.55 * strands(x * 9.0 + at * 40.0) + 0.3 * strands(x * 27.0) + 0.15 * strands(x * 80.0);
        float ends = held * 1.5 - 0.42 * reach;
        wash = smoothstep(ends + 0.012, ends - 0.012, qt_TexCoord0.y) * mix(0.90 + 0.10 * texture(picture, vec2(x * 0.5 + at * 0.4, qt_TexCoord0.y * 0.4)).a, 1.0, held);
    }
    fragColor = ink * shape * wash * qt_Opacity;
}
