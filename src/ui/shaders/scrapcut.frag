#version 440

// a piece of paper with up to six corners and the two shadows it throws: one close to it, one wide
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float pad;
    float edge;
    // size is the paper's, without room for its shadows
    vec2 size;
    vec4 ab;
    vec4 cd;
    vec4 ef;
    vec4 ink;
    vec4 shine;
    vec4 rim;
    vec4 nearby;
    vec4 distant;
    // fall is down and softness of the close shadow, then of the wide one
    vec4 fall;
};

// x is distance outside, below 0 within; y and z the shadow of each softness there
vec3 paper(vec2 p, vec2 q, vec2 soft) {
    vec2 at[6] = vec2[6](ab.xy, ab.zw, cd.xy, cd.zw, ef.xy, ef.zw);
    vec3 r = vec3(-1e5, 1.0, 1.0);
    for (int i = 0; i < 6; ++i) {
        vec2 a = at[i] * size, e = at[i == 5 ? 0 : i + 1] * size - a;
        float l = length(e);
        if (l < 0.01) continue;
        vec2 n = vec2(e.y, -e.x) / l;
        r.x = max(r.x, dot(p - a, n));
        vec2 d = vec2(dot(p - vec2(0.0, q.x) - a, n), dot(p - vec2(0.0, q.y) - a, n));
        r.yz /= 1.0 + exp(clamp(d * 3.4 / max(soft, 0.3), -30.0, 30.0));
    }
    return r;
}

void main() {
    vec2 p = qt_TexCoord0 * (size + 2.0 * pad) - pad;
    vec3 at = paper(p, fall.xz, fall.yw);
    float d = at.x, one = max(fwidth(p.x) + fwidth(p.y), 0.001) * 0.5;
    float cover = clamp(0.5 - d / one, 0.0, 1.0);
    vec4 under = nearby * at.y;
    under += distant * at.z * (1.0 - under.a);
    vec4 sheet = ink;
    float light = clamp(1.0 - p.y / (size.y * 0.6), 0.0, 1.0);
    sheet.rgb = sheet.rgb * (1.0 - shine.a * light) + shine.rgb * light * sheet.a;
    if (edge > 0.0) sheet.rgb = mix(sheet.rgb, sheet.rgb * (1.0 - rim.a) + rim.rgb * sheet.a, clamp(0.5 + (d + edge) / one, 0.0, 1.0));
    fragColor = (under * (1.0 - cover * step(0.01, ink.a)) + sheet * cover) * qt_Opacity;
}
