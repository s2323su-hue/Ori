#version 440
// Liquid Glass for one clock digit.
// The digit is treated as a thick, rounded slab of glass: its blurred shape is a height map,
// whose slope gives a surface normal at every pixel. The normal is used to
//   - bend (refract) the wallpaper seen through it: strongest at the edges, like a lens,
//     with a touch of colour fringing;
//   - catch light: a bright specular streak inside the top-left edges, a fainter one
//     bottom-right, and a Fresnel glow all round the rim;
//   - shade the far edge slightly, so it has depth.
// The flat middle of each stroke stays clear: you see the wallpaper, slightly magnified.
// Compiled to glass.frag.qsb on the Pi at start-up (ori/core/shaders.py).

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec2 texel;       // 1 / size of the digit, in px
    vec2 bgOrigin;    // where the digit sits in the backdrop patch (0..1)
    vec2 bgSize;      // the digit's size relative to the backdrop patch
    float refraction; // how far the edges bend the picture, in px
    float darkMode;   // 1 in dark mode
    float tintMix;    // how much of the digit's palette colour tints the glass
};

layout(binding = 1) uniform sampler2D shape;     // the digit (premultiplied, its palette colour)
layout(binding = 2) uniform sampler2D heightMap;    // the digit, blurred: a soft dome
layout(binding = 3) uniform sampler2D backdrop;  // the wallpaper behind it (a bit larger than the digit)

vec3 behind(vec2 uv) {
    vec2 p = bgOrigin + uv * bgSize;
    return texture(backdrop, clamp(p, vec2(0.001), vec2(0.999))).rgb;
}

void main() {
    vec2 uv = qt_TexCoord0;
    vec4 s = texture(shape, uv);
    float a = s.a;
    if (a < 0.004) { fragColor = vec4(0.0); return; }

    // Surface normal from the height map's slope (a few px apart for a smooth result).
    vec2 d = texel * 3.0;
    float hl = texture(heightMap, uv - vec2(d.x, 0.0)).a;
    float hr = texture(heightMap, uv + vec2(d.x, 0.0)).a;
    float hu = texture(heightMap, uv - vec2(0.0, d.y)).a;
    float hd = texture(heightMap, uv + vec2(0.0, d.y)).a;
    vec2 slope = vec2(hr - hl, hd - hu);
    vec3 n = normalize(vec3(-slope * 9.0, 1.0));      // n.xy points outwards near the edges
    float edge = 1.0 - n.z;                            // 0 in the flat middle, towards 1 at the rim

    // Refraction: a convex lens pulls the picture inwards at the edges (magnifies it),
    // red bent a little less than blue for a hint of dispersion.
    vec2 bend = -n.xy * refraction * texel;
    vec3 col;
    col.r = behind(uv + bend * 0.92).r;
    col.g = behind(uv + bend).g;
    col.b = behind(uv + bend * 1.08).b;
    // A light frost, softer at the edges where the glass is thicker.
    vec2 f = texel * (1.5 + 3.0 * edge);
    col = col * 0.5 + 0.125 * (behind(uv + bend + vec2(f.x, f.y)) + behind(uv + bend - vec2(f.x, f.y))
                             + behind(uv + bend + vec2(f.x, -f.y)) + behind(uv + bend + vec2(-f.x, f.y)));

    // Glass is brighter and a bit more vivid than what's behind it.
    float lum = dot(col, vec3(0.299, 0.587, 0.114));
    col = mix(vec3(lum), col, 1.18);
    col = col * (darkMode > 0.5 ? 1.10 : 1.04) + (darkMode > 0.5 ? 0.05 : 0.06);
    col = mix(col, vec3(1.0), darkMode > 0.5 ? 0.06 : 0.12);   // a faint milky body, so it reads over busy pictures

    // The digit's own colour, as a faint tint in the glass.
    vec3 tint = s.rgb / max(a, 0.001);
    col = mix(col, tint, tintMix * (0.6 + 0.4 * edge));

    // Light from the top-left (and a weaker bounce from the bottom-right).
    vec3 L1 = normalize(vec3(-0.55, -0.65, 0.55));
    vec3 L2 = normalize(vec3(0.6, 0.7, 0.45));
    vec3 V = vec3(0.0, 0.0, 1.0);
    float spec1 = pow(max(dot(n, normalize(L1 + V)), 0.0), 28.0);
    float spec2 = pow(max(dot(n, normalize(L2 + V)), 0.0), 40.0);
    float rim = smoothstep(0.03, 0.30, edge);           // 0 in the flat middle, 1 on the curved edge
    float fresnel = rim * rim;
    float shade = max(dot(normalize(n.xy + 1e-5), -L1.xy), 0.0) * rim;   // the edge facing away from the light

    col += vec3(1.0) * (spec1 * (darkMode > 0.5 ? 0.75 : 0.95) + spec2 * 0.35);
    col += vec3(1.0) * fresnel * (darkMode > 0.5 ? 0.16 : 0.24);
    col *= 1.0 - shade * (darkMode > 0.5 ? 0.30 : 0.18);

    fragColor = vec4(clamp(col, 0.0, 1.0), 1.0) * a * qt_Opacity;
}
