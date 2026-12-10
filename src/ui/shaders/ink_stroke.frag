#version 440

// a scanned stroke in one colour, whose ends keep their size while its middle stretches
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(binding = 1) uniform sampler2D shape;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float run;
    // ends as left, top, right, bottom, cut in shares of the picture, rims of the item
    vec4 cut;
    vec4 rims;
    vec4 ink;
    // size is the picture's, in pixels
    vec2 size;
    float part;
};

// returns position and speed, as fwidth blurs slice seams; a squeezed-out middle is cut short
vec2 slice(float at, vec2 cuts, vec2 ends) {
    float left = cuts.x / max(ends.x, 0.0001), right = cuts.y / max(ends.y, 0.0001);
    if (at < ends.x) return vec2(at * left, left);
    if (at > 1.0 - ends.y) return vec2(1.0 - (1.0 - at) * right, right);
    float speed = (1.0 - cuts.x - cuts.y) / max(1.0 - ends.x - ends.y, 0.0001), most = 4.0 * max(left, right);
    if (most > 0.0) speed = min(speed, most);
    return vec2(cuts.x + (at - ends.x) * speed, speed);
}

void main() {
    vec2 px = fwidth(qt_TexCoord0), across = slice(qt_TexCoord0.x, cut.xz, rims.xz) * part, down = slice(qt_TexCoord0.y, cut.yw, rims.yw);
    vec2 at = vec2(across.x, down.x);
    // squeezed one way only, it is sampled several times that way, or edges turn to steps
    vec2 far = px * vec2(across.y, down.y), texels = far * size;
    float most = max(texels.x, texels.y), uneven = clamp(most / max(min(texels.x, texels.y), 1.0), 1.0, 8.0), looks = ceil(uneven);
    vec2 along = texels.x > texels.y ? vec2(far.x, 0.0) : vec2(0.0, far.y);
    float sum = 0.0;
    for (int i = 0; i < 8; i++)
        if (float(i) < looks) sum += textureLod(shape, at + along * ((float(i) + 0.5) / looks - 0.5), log2(max(most / uneven, 1.0))).a;
    fragColor = ink * (sum / looks) * smoothstep(run * 1.03, run * 1.03 - 0.03, qt_TexCoord0.x) * qt_Opacity;
}
