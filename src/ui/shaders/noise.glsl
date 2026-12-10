// small whole numbers, so that neighbouring cells agree at their borders
float permute(float x) { return mod((34.0 * x + 1.0) * x, 289.0); }
float hash(vec2 p) {
    p = mod(floor(p), 289.0);
    return fract(permute(permute(p.x) + p.y) / 41.0);
}
float noise(vec2 p) {
    vec2 i = floor(p), f = fract(p);
    f = f * f * (3.0 - 2.0 * f);
    return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x), mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), f.x), f.y);
}
