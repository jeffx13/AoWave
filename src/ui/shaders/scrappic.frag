#version 440

// a picture of the album: stretched between its edges or laid out as a tile, toned down for the night,
// washed in a colour, with round corners and a thin light rim where dark paper lies on dark
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(binding = 1) uniform sampler2D source;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float halo;
    vec2 size;
    // lap is the size of one repeat, 0 for none
    vec2 lap;
    vec2 from;
    // rim in points, cut in shares of the picture, as left, top, right, bottom
    vec4 rim;
    vec4 cut;
    vec4 red;
    vec4 green;
    vec4 blue;
    vec4 wash;
    // the radius of each corner from the top left, clockwise
    vec4 corners;
    // shadows of a torn edge, close and wide; fall is down and softness of each
    vec4 nearby;
    vec4 distant;
    vec4 fall;
    // wide is the picture's own width in points
    float wide;
};

// x where p lies in the picture, y how much of it a point takes
vec2 along(float p, float all, float a, float b, float ca, float cb) {
    if (p < a) return vec2(p * ca / a, ca / a);
    if (p > all - b) return vec2(1.0 - (all - p) * cb / b, cb / b);
    float s = (1.0 - ca - cb) / max(all - a - b, 0.001);
    return vec2(ca + (p - a) * s, s);
}

vec4 at(vec2 p, vec2 dx, vec2 dy) {
    vec2 uv, k;
    if (lap.x > 0.0) {
        k = 1.0 / lap;
        uv = fract((p + from) * k);
    } else {
        vec2 x = along(p.x, size.x, rim.x, rim.z, cut.x, cut.z), y = along(p.y, size.y, rim.y, rim.w, cut.y, cut.w);
        uv = clamp(vec2(x.x, y.x), 0.0, 1.0);
        k = vec2(x.y, y.y);
    }
    return textureGrad(source, uv, dx * k, dy * k);
}

// the outline alone, blurred by about soft points
float shape(vec2 p, float soft) {
    vec2 x = along(p.x, size.x, rim.x, rim.z, cut.x, cut.z), y = along(p.y, size.y, rim.y, rim.w, cut.y, cut.w);
    float level = log2(max(1.0, soft * x.y * wide));
    return textureLod(source, clamp(vec2(x.x, y.x), 0.0, 1.0), level).a;
}

void main() {
    vec2 p = qt_TexCoord0 * size, dx = dFdx(p), dy = dFdy(p);
    vec4 c = at(p, dx, dy);
    vec4 plain = vec4(c.rgb / max(c.a, 0.004), 1.0);
    vec3 toned = clamp(vec3(dot(red, plain), dot(green, plain), dot(blue, plain)), 0.0, 1.0) * wash.rgb;
    vec4 all = vec4(toned * c.a, c.a);
    if (halo > 0.0) {
        float near = max(max(at(p + vec2(0.9, 0.0), dx, dy).a, at(p - vec2(0.9, 0.0), dx, dy).a),
                         max(at(p + vec2(0.0, 0.9), dx, dy).a, at(p - vec2(0.0, 0.9), dx, dy).a));
        all += vec4(halo * near * (1.0 - c.a));
    }
    if (distant.a > 0.0 && c.a < 0.999) {
        float close_ = shape(p - vec2(0.0, fall.x), fall.y), far_ = 0.0;
        for (int i = 0; i < 5; ++i) far_ += shape(p - vec2(0.0, fall.z + fall.w * (float(i) - 2.0) * 0.5), fall.w) * 0.2;
        vec4 under = nearby * close_;
        under += distant * far_ * (1.0 - under.a);
        all += under * (1.0 - all.a);
    }
    // a tile has an edge of its own, which must be smooth where it lies askew
    float r = p.x < size.x * 0.5 ? (p.y < size.y * 0.5 ? corners.x : corners.w) : (p.y < size.y * 0.5 ? corners.y : corners.z);
    vec2 q = abs(p - size * 0.5) - size * 0.5 + r;
    float outside = length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - r;
    float cover = lap.x > 0.0 || r > 0.0 ? clamp(-outside / max(fwidth(outside), 0.0001), 0.0, 1.0) : 1.0;
    fragColor = all * cover * qt_Opacity;
}
