#version 440
// one unit is a pixel of the page
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(binding = 1) uniform sampler2D first;
layout(binding = 2) uniform sampler2D second;
layout(binding = 3) uniform sampler2D third;
layout(binding = 4) uniform sampler2D firstInk;
layout(binding = 5) uniform sampler2D secondInk;
layout(binding = 6) uniform sampler2D thirdInk;
// what stands still, behind the sheet and over it
layout(binding = 7) uniform sampler2D back;
layout(binding = 8) uniform sampler2D front;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float run;
    float high;
    // 0 without pictures
    float drawn;
};

const vec3 INK = vec3(0.106, 0.09, 0.094);

// how far round a roller, from -1 to 1
float round_(float y, float at) { return clamp((y - at) / 34.0, -1.0, 1.0); }
// how much more of the sheet there is up to here than if it lay flat
float more(float y, float at) {
    float q = round_(y, at);
    return 34.0 * (asin(0.9055 * q) / 0.9055 - q + 0.2509);
}
float skin(vec2 p, float at, float from, float to, float r, float turn) {
    float q = (p.y - at) / (r - 2.0);
    if (abs(q) >= 1.0 || p.x < from + r * 0.34 || p.x > to - r * 0.34) return 0.0;
    float a = asin(q), gap = 0.6981317, off = mod(a - turn + gap * 0.5, gap) - gap * 0.5;
    return 0.3 * cos(a) * smoothstep(1.3, 0.5, abs(off) * cos(a) * (r - 2.0));
}

void main() {
    vec2 p = vec2(qt_TexCoord0.x * 216.0, qt_TexCoord0.y * high);
    vec4 all = vec4(0.0);
    vec2 still = vec2(qt_TexCoord0.x, p.y / 658.0);
    if (still.y < 1.0) all = texture(back, still);

    float bent = 0.0;
    for (int i = 0; i < 3; ++i) {
        float q = round_(p.y, 226.0 + 140.0 * float(i));
        bent += sqrt(1.0 - q * q);
    }
    float wide = 134.0 + bent * 14.0, x = (p.x - 108.0) / wide * 134.0 + 67.0, edge = abs(p.x - 108.0) - wide * 0.5;
    if (p.y > 40.0 && edge < 2.0) {
        float s = mod(p.y + more(p.y, 226.0) + more(p.y, 366.0) + more(p.y, 506.0) - run, 237.0);
        float place = floor(s / 79.0), y = s - place * 79.0 - 4.0;
        vec2 uv = vec2(x - 8.0, y) / vec2(118.0, 66.0);
        vec3 paper = vec3(1.0, 0.996, 0.984);
        bool pencil = p.y < 156.0;
        vec2 far = abs(uv - 0.5) * vec2(118.0, 66.0) - vec2(59.0, 33.0);
        float rim = max(far.x, far.y);
        if (rim < 0.0 && drawn > 0.0) {
            vec3 seen = place < 0.5 ? texture(first, uv).rgb : place < 1.5 ? texture(second, uv).rgb : texture(third, uv).rgb;
            float line = place < 0.5 ? texture(firstInk, uv).b : place < 1.5 ? texture(secondInk, uv).b : texture(thirdInk, uv).b;
            if (pencil) paper = mix(paper, vec3(0.247, 0.624, 0.839), line);
            else paper = p.y < 296.0 ? vec3(1.0, 1.0, seen.b) : p.y < 436.0 ? vec3(1.0, seen.g, seen.b) : seen;
        }
        paper = mix(paper, pencil ? vec3(0.247, 0.624, 0.839) : INK, smoothstep(1.4, 0.6, abs(rim)));
        paper = mix(paper, INK, smoothstep(-0.6, 0.0, edge));
        all = vec4(paper, 1.0);
    }
    if (still.y < 1.0) {
        vec4 over = texture(front, still);
        all = over + all * (1.0 - over.a);
    }
    float turned = skin(p, 38.0, 34.0, 176.0, 30.0, run / 30.0) + skin(p, 156.0, 26.0, 190.0, 23.0, run / 23.0)
                   + skin(p, 296.0, 26.0, 190.0, 23.0, run / 23.0 + 2.0) + skin(p, 436.0, 26.0, 190.0, 23.0, run / 23.0 + 4.0)
                   + skin(p, 592.0, 30.0, 186.0, 21.0, run / 21.0);
    all.rgb = mix(all.rgb, INK * all.a, turned);
    fragColor = all * qt_Opacity;
}
