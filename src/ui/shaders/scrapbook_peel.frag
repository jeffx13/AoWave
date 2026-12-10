#version 440

// what is past the fold rolls round a thin cylinder and lies back over the rest
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(binding = 1) uniform sampler2D source;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    // the room round the sticker for what is rolled back
    float pad;
    float fold;
    float roll;
    float lift;
    // oval is a round outline, so that peeling starts at the round edge
    float oval;
    // 1 where only the mark it left is drawn
    float ghost;
    float dark;
    vec2 size;
    vec2 way;
};

// coarser mips for the shadow, which is soft
float blur = 0.0;

vec4 face(vec2 p) {
    if (p.x < 0.0 || p.y < 0.0 || p.x > size.x || p.y > size.y) return vec4(0.0);
    return texture(source, p / size, blur);
}

float start() {
    if (oval > 0.5) return dot(size * 0.5, way) - length(size * 0.5 * way);
    return min(0.0, way.x * size.x) + min(0.0, way.y * size.y);
}

vec4 over(vec4 top, vec4 under) { return top + under * (1.0 - top.a); }

vec4 back(vec2 p, float light) {
    vec4 c = face(p);
    vec3 paper = mix(vec3(0.95, 0.935, 0.895), c.rgb / max(c.a, 0.001), 0.07);
    return vec4(paper * light, 1.0) * c.a;
}

// the sticker at p, raised gets the part of it that is off the paper
vec4 sticker(vec2 p, out float raised) {
    raised = 0.0;
    if (fold <= 0.0) return face(p);
    float u = dot(p, way) - start(), v = u - fold, half_ = 3.14159265 * roll;
    vec4 c = vec4(0.0);
    if (v >= 0.0) c = face(p);
    else if (-v <= roll) {
        float a = asin(clamp(-v / roll, 0.0, 1.0));
        float u0 = fold - roll * a;
        vec4 low = face(p + way * (u0 - u));
        c = vec4(low.rgb * (1.0 - 0.28 * a), low.a);
        float u1 = fold - roll * (3.14159265 - a);
        if (u1 >= 0.0) {
            vec4 up = back(p + way * (u1 - u), 0.74 + 0.26 * cos(a));
            raised = up.a;
            c = over(up, c);
        }
    }
    float u2 = fold - half_ - v;
    if (v >= 0.0 && u2 >= 0.0 && u2 <= fold - half_) {
        vec4 flap = back(p + way * (u2 - u), 0.97 - 0.1 * exp(-v / max(roll, 1.0)));
        raised = max(raised, flap.a);
        c = over(flap, c);
    }
    return c;
}

void main() {
    vec2 p = qt_TexCoord0 * (size + 2.0 * pad) - pad;
    float raised;
    vec4 c = sticker(p, raised);
    if (ghost > 0.5) {
        float a = face(p).a, ring = 0.0;
        for (int i = 0; i < 8; ++i) {
            float t = float(i) * 0.7854;
            ring = max(ring, abs(a - face(p + vec2(cos(t), sin(t)) * 1.4).a));
        }
        vec3 ink = dark > 0.5 ? vec3(0.96, 0.92, 0.85) : vec3(0.21, 0.17, 0.14);
        float alpha = clamp(a * 0.07 + ring * 0.3, 0.0, 1.0);
        fragColor = vec4(ink * alpha, alpha) * qt_Opacity;
        return;
    }
    vec2 off = vec2(1.2, 2.2) + lift * vec2(7.0, 15.0);
    float soft = 1.8 + lift * 8.0, shade = 0.0, unused;
    blur = 2.5 + lift * 1.5;
    for (int i = 0; i < 13; ++i) {
        float t = float(i) * 0.5236;
        vec2 j = i == 12 ? vec2(0.0) : vec2(cos(t), sin(t)) * soft * (i % 2 == 0 ? 1.0 : 0.5);
        shade += sticker(p - off + j, unused).a;
    }
    blur = 0.0;
    shade *= (0.34 - 0.1 * lift) / 13.0;
    if (fold > 0.0 && raised < 0.5 && c.a > 0.0) {
        float cast_;
        sticker(p - vec2(3.0, 6.0), cast_);
        c.rgb *= 1.0 - 0.2 * cast_;
    }
    fragColor = (c + vec4(vec3(0.0), shade) * (1.0 - c.a)) * qt_Opacity;
}
