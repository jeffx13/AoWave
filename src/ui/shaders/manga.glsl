// how far p lies within the edge from a to b, the corners going round clockwise
float within(vec2 p, vec2 a, vec2 b) {
    vec2 e = b - a;
    float l = length(e);
    return l < 0.001 ? 1e5 : (e.x * (p.y - a.y) - e.y * (p.x - a.x)) / l;
}

float solid(float d) { return clamp(d / max(fwidth(d), 0.0001) + 0.5, 0.0, 1.0); }

// good to a few hundred cells, on every graphics card the same
float hash(vec2 p) {
    vec3 q = fract(vec3(p.xyx) * 0.1031);
    q += dot(q, q.yzx + 33.33);
    return fract((q.x + q.y) * q.z);
}

float noise(vec2 p) {
    vec2 i = floor(p), f = fract(p);
    f = f * f * (3.0 - 2.0 * f);
    return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x), mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), f.x), f.y);
}
