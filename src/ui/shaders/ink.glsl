// a master's ink for the stage: L is how light the picture is, M its shape, q where it lies in the part that shows (box).
// dark says how it stands: 0 its dark parts as ink (c1) on the page's paper, 1 the same as light ink (c2) by night,
// 2 a cut-out from c3 to c2 that hides what is behind it, 4 its light parts alone, as by moonlight.
// glow lets it run wet over the paper from spot, flash is how far that is, edge fades its four sides, air.x thins it
vec4 inked(vec2 q, float L, float M) {
    vec2 at = q * px;
    float grain = noise(at / 34.0) * 0.55 + noise(at / 11.0) * 0.3 + noise(at / 3.7) * 0.15;
    float run_ = glow * (flash + 1.1) - length((q - spot) * vec2(px.x / px.y, 1.0)) - grain * 0.9;
    float wet = smoothstep(0.0, 0.10, run_), rim_ = wet * smoothstep(0.46, 0.08, run_);
    float side = smoothstep(0.0, edge.x + 1e-4, q.x) * smoothstep(0.0, edge.y + 1e-4, 1.0 - q.x)
               * smoothstep(0.0, edge.z + 1e-4, q.y) * smoothstep(0.0, edge.w + 1e-4, 1.0 - q.y);
    float solid = M * wet * air.x * side, D = clamp((1.0 - L) * (1.0 + rim_ * 0.7), 0.0, 1.0) * solid;
    if (dark > 3.5) return vec4(c2, pow(L, 2.1) * solid);
    if (dark > 1.5) return vec4(mix(c3, c2, L), solid);
    return dark > 0.5 ? vec4(c2, D * 0.94) : vec4(c1, D);
}

bool outside(vec2 u) { return u.x < 0.0 || u.x > 1.0 || u.y < 0.0 || u.y > 1.0; }
