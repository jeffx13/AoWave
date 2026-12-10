#version 440

// one slice of a punch card: its head with the corner cut off, a row of it, or its foot
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(binding = 1) uniform sampler2D source;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float pad;
    float first;
    float last;
    // where on the page the slice begins, so the paper runs on from one to the next
    float at;
    // rim is the width of the sides, then the height of head and foot
    vec2 rim;
    vec2 size;
    // corner is the size of the cut corner, 0 for none
    vec2 corner;
    vec4 red;
    vec4 green;
    vec4 blue;
    vec4 nearby;
    vec4 distant;
    vec4 fall;
};

const vec2 CUT = vec2(70.0 / 640.0, 60.0 / 420.0);

vec4 card(vec2 p, vec2 dx, vec2 dy) {
    vec2 k = vec2(p.x < rim.x || p.x > size.x - rim.x ? CUT.x / rim.x : (1.0 - 2.0 * CUT.x) / (size.x - 2.0 * rim.x), CUT.y / rim.y);
    float u = p.x < rim.x ? p.x * k.x : p.x > size.x - rim.x ? 1.0 - (size.x - p.x) * k.x : CUT.x + (p.x - rim.x) * k.x;
    float mid = CUT.y + (1.0 - 2.0 * CUT.y) * abs(mod((p.y + at) / 150.0, 2.0) - 1.0);
    vec4 c = textureGrad(source, vec2(u, mid), dx * k, dy * k);
    if (first > 0.5) c = mix(textureGrad(source, vec2(u, p.y * k.y), dx * k, dy * k), c, smoothstep(rim.y * 0.7, rim.y * 1.4, p.y));
    if (last > 0.5) c = mix(textureGrad(source, vec2(u, 1.0 - (size.y - p.y) * k.y), dx * k, dy * k), c, smoothstep(rim.y * 0.7, rim.y * 1.4, size.y - p.y));
    return c;
}

// x is how far outside, y and z the shade of each softness
vec3 paper(vec2 p) {
    vec2 n = normalize(vec2(corner.y, -corner.x) + vec2(0.0001, 0.0));
    float d[5] = float[5](-p.x, p.x - size.x, first > 0.5 ? -p.y : -1e4, last > 0.5 ? p.y - size.y : -1e4,
                          first > 0.5 && corner.x > 0.0 ? dot(p - vec2(size.x - corner.x, 0.0), n) : -1e4);
    float all = -1e5;
    vec2 s = vec2(1.0);
    for (int i = 0; i < 5; ++i) {
        all = max(all, d[i]);
        float down = i == 2 ? 1.0 : i == 3 ? -1.0 : i == 4 ? -n.y : 0.0;
        s /= 1.0 + exp(clamp((vec2(d[i]) + down * fall.xz) * 3.4 / max(fall.yw, 0.3), -30.0, 30.0));
    }
    return vec3(all, s);
}

void main() {
    vec2 p = qt_TexCoord0 * (size + vec2(2.0 * pad, (first + last) * pad)) - vec2(pad, first * pad);
    vec3 at_ = paper(p);
    float one = max(fwidth(p.x) + fwidth(p.y), 0.001) * 0.5, cover = clamp(0.5 - at_.x / one, 0.0, 1.0);
    vec4 under = nearby * at_.y;
    under += distant * at_.z * (1.0 - under.a);
    vec4 c = card(clamp(p, vec2(0.0), size), dFdx(p), dFdy(p));
    cover *= c.a;
    c = vec4(c.rgb / max(c.a, 0.004), 1.0);
    c.rgb = clamp(vec3(dot(red, c), dot(green, c), dot(blue, c)), 0.0, 1.0);
    fragColor = mix(under, c, cover) * qt_Opacity;
}
