#version 440

// a picture cut to a shape whose edges keep their size
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(binding = 1) uniform sampler2D source;
layout(binding = 2) uniform sampler2D mask;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    // 1 drains its colours
    float grey;
    // how far it has come in, from its upper left corner
    float run;
    vec2 crop;
    vec2 from;
    // the shape's edges, cut in shares of the shape, rim in shares of the frame
    vec2 cut;
    vec2 rim;
    // seep soaks colour back from spot; shaped is width over height
    float seep;
    vec2 spot;
    float shaped;
};

float slice(float at, float cuts, float ends) {
    if (at < ends) return at / ends * cuts;
    if (at > 1.0 - ends) return 1.0 - (1.0 - at) / ends * cuts;
    return mix(cuts, 1.0 - cuts, (at - ends) / max(1.0 - 2.0 * ends, 0.0001));
}

float ragged(float x) {
    float i = floor(x), f = fract(x);
    return mix(fract(sin(i * 127.1) * 43758.5), fract(sin((i + 1.0) * 127.1) * 43758.5), f);
}

float grain(vec2 p) {
    vec2 i = floor(p), f = fract(p);
    f = f * f * (3.0 - 2.0 * f);
    float a = ragged(i.x + i.y * 57.0), b = ragged(i.x + 1.0 + i.y * 57.0);
    float c = ragged(i.x + (i.y + 1.0) * 57.0), d = ragged(i.x + 1.0 + (i.y + 1.0) * 57.0);
    return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}

void main() {
    vec2 at = from + qt_TexCoord0 * crop;
    vec4 c = texture(source, at);
    float inside = step(0.0, at.x) * step(at.x, 1.0) * step(0.0, at.y) * step(at.y, 1.0);
    float light = clamp((dot(c.rgb, vec3(0.2126, 0.7152, 0.0722)) - 0.5 * c.a) * 1.22 + 0.5 * c.a, 0.0, c.a);
    float drained = grey, front = 0.0;
    if (seep > 0.001 && grey > 0.0) {
        vec2 p = qt_TexCoord0 * vec2(shaped, 1.0);
        float far = length(p - spot * vec2(shaped, 1.0)) + (grain(p * 9.0) - 0.5) * 0.34 + (grain(p * 31.0) - 0.5) * 0.12;
        float reach = seep * (length(vec2(shaped, 1.0)) + 0.3);
        float soaked = smoothstep(0.07, -0.02, far - reach);
        drained = grey * (1.0 - soaked);
        front = smoothstep(0.09, 0.0, abs(far - reach)) * (1.0 - smoothstep(0.75, 1.0, seep));
    }
    c.rgb = mix(c.rgb, vec3(min(light * 1.06, c.a)), drained);
    c.rgb *= 1.0 - 0.3 * front;
    float shape = texture(mask, vec2(slice(qt_TexCoord0.x, cut.x, rim.x), slice(qt_TexCoord0.y, cut.y, rim.y))).a;
    float far = (qt_TexCoord0.x + qt_TexCoord0.y) * 0.5 + (ragged((qt_TexCoord0.x - qt_TexCoord0.y) * 22.0) - 0.5) * 0.16;
    float come = run > 0.999 ? 1.0 : clamp((run * 1.2 - 0.1 - far) * 40.0, 0.0, 1.0);
    fragColor = c * inside * shape * come * qt_Opacity;
}
