#version 440

// a card ticket: a stub in patterned paper, a dotted line to tear it off at, a notch at each end of
// the line, and a hole punched into the stub once it is used up
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(binding = 1) uniform sampler2D source;
layout(binding = 2) uniform sampler2D pattern;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float pad;
    float stub;
    float notch;
    float punched;
    float dark;
    // how far the stub is torn off, 0 to 1
    float torn;
    vec2 size;
    vec4 nearby;
    vec4 distant;
    vec4 fall;
    vec4 red;
    vec4 green;
    vec4 blue;
    // lap is one repeat of the card's paper and of the stub's
    vec2 lap;
};

float outside(vec2 p) {
    vec2 q = abs(p - size * 0.5) - size * 0.5;
    float d = length(max(q, 0.0)) + min(max(q.x, q.y), 0.0);
    d = max(d, notch - min(length(p - vec2(stub, 0.0)), length(p - vec2(stub, size.y))));
    if (punched > 0.5) d = max(d, notch * 1.06 - length(p - vec2(stub * 0.218, size.y - stub * 0.256)));
    return d;
}

float shade(float d, float soft) { return 1.0 / (1.0 + exp(clamp(d * 3.4 / max(soft, 0.3), -30.0, 30.0))); }

void main() {
    vec2 p = qt_TexCoord0 * (size + 2.0 * pad) - pad, dx = dFdx(p), dy = dFdy(p);
    float d = outside(p), one = max(fwidth(p.x) + fwidth(p.y), 0.001) * 0.5;
    float cover = clamp(0.5 - d / one, 0.0, 1.0);
    vec4 under = nearby * shade(outside(p - vec2(0.0, fall.x)), fall.y);
    under += distant * shade(outside(p - vec2(0.0, fall.z)), fall.w) * (1.0 - under.a);
    vec4 card = vec4(mix(textureGrad(source, fract(p / lap.x), dx / lap.x, dy / lap.x).rgb, vec3(0.980, 0.957, 0.902), 0.66), 1.0);
    vec3 body = dark > 0.5 ? clamp(vec3(dot(red, card), dot(green, card), dot(blue, card)), 0.0, 1.0) : card.rgb;
    vec3 end = textureGrad(pattern, fract(p / lap.y), dx / lap.y, dy / lap.y).rgb;
    float bright = length((p - vec2(stub, size.y) * 0.5) / vec2(stub * 0.6, size.y * 0.62));
    end = mix(end, vec3(1.0, 0.980, 0.933), 0.91 * (1.0 - smoothstep(0.4, 1.0, bright)));
    vec2 dot_ = vec2(p.x - stub + 1.5, mod(p.y, size.y / floor(size.y / 7.0)) - 3.5);
    end = mix(end, vec3(0.29, 0.20, 0.125), 0.6 * clamp(0.5 - (length(dot_) - 1.2) / one, 0.0, 1.0));
    if (dark > 0.5) end *= 0.86;
    float left = clamp(0.5 - (p.x - stub) / one, 0.0, 1.0);
    vec3 c = mix(body, end, left);
    float gone = 1.0 - torn * left;
    fragColor = (under * (1.0 - cover) + vec4(c, 1.0) * cover) * gone * qt_Opacity;
}
