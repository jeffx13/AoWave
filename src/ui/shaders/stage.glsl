// what one layer of a Stage is told: stage.cpp fills it by these names
layout(std140, binding = 0) uniform Layer {
    vec4 at, view, soft, grid, place, box, edge, jig;
    vec3 ink;  float t;
    vec3 mul;  float run;
    vec3 air;  float claw;
    vec3 c1;   float fade;
    vec3 c2;   float tint;
    vec3 c3;   float gone;
    vec3 fill; float ratio;
    vec3 rim;  float q;
    vec2 size, px, spot, jam;
    float turn, k, dark, glow, flash, lw;
};

#ifndef VERTEX
layout(location = 0) in vec2 v;
layout(location = 0) out vec4 o;
layout(binding = 1) uniform sampler2D pic;
// where the water runs (red, green) and where it foams or a lamp burns (blue)
layout(binding = 2) uniform sampler2D flow;

// in whole numbers, since a rounding that differs from cell to cell would cut the noise at their borders
float hash(vec2 p) {
    uvec2 q = uvec2(ivec2(p)) * uvec2(1597334673u, 3812015801u);
    return float((q.x ^ q.y) * 1597334673u) / 4294967296.0;
}

float noise(vec2 p) {
    vec2 i = floor(p), f = fract(p);
    f = f * f * (3.0 - 2.0 * f);
    return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x),
               mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), f.x), f.y);
}

vec2 swirl(vec2 p, float t) {
    float n = noise(p * 9.0) * 9.0;
    return vec2(cos(t * 2.1 + n), sin(t * 2.6 + n * 1.3));
}

// two copies of the picture slide along its own lines and take turns, so the slide has no end
vec4 stream(vec2 u) {
    vec4 f = texture(flow, u);
    vec2 b = vec2(1.0, 1.0 / ratio);
    vec2 k = swirl(u * vec2(1.0, ratio) * 2.0, t) * claw * f.b;
    vec4 g = texture(flow, u + k * b);
    vec2 d = g.rg * 2.0 - 1.0;
    d *= step(0.06, length(d)) * run * (1.0 - 0.75 * g.b);
    float q = fract(t * 0.55 + noise(u * 7.0) * 0.35), r = fract(q + 0.5), m = abs(q - 0.5) * 2.0;
    vec2 v = u + k * b;
    vec3 c = mix(texture(pic, v - d * (q - 0.5) * b).rgb, texture(pic, v - d * (r - 0.5) * b).rgb, m);
    return vec4(c, texture(pic, v).a);
}

vec4 out_(vec4 s) {
    vec3 c = mix(s.rgb * mul, ink, tint);
    float a = s.a * fade;
    return vec4(c * a, a);
}

// a plate's last step: its upper and lower edges fade as far as `soft` says, in shares of its height; u lies on the picture
vec4 plate(vec4 s, vec2 u) {
    float y = (u.y - view.y) / view.w;
    s.a *= smoothstep(0.0, soft.x + 1e-5, y) * smoothstep(0.0, soft.y + 1e-5, 1.0 - y);
    return out_(s);
}

float eat(vec2 u) {
    return gone <= 0.0 ? 1.0 : smoothstep(gone - 0.04, gone + 0.04, noise(u * vec2(26.0, 26.0 * ratio)) * 0.55
                                                                  + noise(u * vec2(9.0, 9.0 * ratio) + 4.0) * 0.45);
}
#endif
