// Metal source for OpenWall's built-in animated wallpapers.
// Compiled at runtime with MTLDevice.makeLibrary(source:), so the app needs no
// Metal resource bundle. CI extracts the text between the BEGIN/END markers and
// compiles it with `xcrun metal` to catch shader errors (scripts/check-shaders.sh).
//
// Every wallpaper is a fragment function `ow_<id>` drawn over one fullscreen
// triangle. All of them are original procedural art, MIT licensed with the app.

enum ShaderSource {
    static let metal = """
// BEGIN METAL
#include <metal_stdlib>
using namespace metal;

struct VOut {
    float4 position [[position]];
    float2 uv;   // 0...1, origin bottom-left
};

struct Uniforms {
    float time;
    float2 resolution;
};

vertex VOut ow_vertex(uint vid [[vertex_id]]) {
    float2 p = float2(float((vid << 1) & 2), float(vid & 2));
    VOut out;
    out.position = float4(p * 2.0 - 1.0, 0.0, 1.0);
    out.uv = p;
    return out;
}

// ---------- helpers ----------

static float hash21(float2 p) {
    p = fract(p * float2(123.34, 456.21));
    p += dot(p, p + 45.32);
    return fract(p.x * p.y);
}

static float vnoise(float2 p) {
    float2 i = floor(p);
    float2 f = fract(p);
    float a = hash21(i);
    float b = hash21(i + float2(1.0, 0.0));
    float c = hash21(i + float2(0.0, 1.0));
    float d = hash21(i + float2(1.0, 1.0));
    float2 w = f * f * (3.0 - 2.0 * f);
    return mix(mix(a, b, w.x), mix(c, d, w.x), w.y);
}

static float fbm(float2 p) {
    float value = 0.0;
    float amp = 0.5;
    float2x2 rot = float2x2(float2(1.6, 1.2), float2(-1.2, 1.6));
    for (int i = 0; i < 5; i++) {
        value += amp * vnoise(p);
        p = rot * p;
        amp *= 0.5;
    }
    return value;
}

// Centered coordinates, y in -0.5...0.5, x scaled by aspect ratio.
static float2 centered(float2 uv, float2 res) {
    return (uv - 0.5) * float2(res.x / max(res.y, 1.0), 1.0);
}

static float3 stars(float2 uv, float2 res, float time, float density) {
    float2 cell = floor(uv * res / 3.0);
    float s = hash21(cell);
    float twinkle = 0.5 + 0.5 * sin(time * 1.5 + s * 120.0);
    return float3(step(1.0 - density, s) * twinkle);
}

static float grain(float2 uv, float2 res, float time) {
    return (hash21(uv * res + fract(time) * 17.0) - 0.5) * 0.012;
}

// ---------- Aurora ----------

fragment float4 ow_aurora(VOut in [[stage_in]], constant Uniforms& u [[buffer(0)]]) {
    float2 p = centered(in.uv, u.resolution);
    float t = u.time * 0.05;
    float3 col = mix(float3(0.03, 0.05, 0.14), float3(0.005, 0.01, 0.04), in.uv.y);
    col += stars(in.uv, u.resolution, u.time, 0.0025) * 0.7 * smoothstep(0.3, 0.9, in.uv.y);
    for (int i = 0; i < 3; i++) {
        float fi = float(i);
        float band = p.y - 0.12 + 0.09 * fi
            + 0.13 * sin(p.x * 1.4 + t * 3.0 + fi * 1.7)
            + 0.12 * (fbm(float2(p.x * 1.8 + t * 2.0, fi * 3.1 + t)) - 0.5);
        float x = band * 7.0;
        float glow = exp(-x * x);
        float curtain = exp(-max(band, 0.0) * 4.0) * step(0.0, band) * 0.35;
        float rays = fbm(float2(p.x * 9.0 + fi * 3.0, t * 5.0));
        float3 tint = mix(float3(0.10, 0.95, 0.55), float3(0.55, 0.25, 0.95), fi * 0.5);
        col += tint * (glow + curtain) * (0.35 + 0.9 * rays) * 0.6;
    }
    col += grain(in.uv, u.resolution, u.time);
    return float4(col, 1.0);
}

// ---------- Gradient blobs (mesh gradient) ----------

fragment float4 ow_blobs(VOut in [[stage_in]], constant Uniforms& u [[buffer(0)]]) {
    float2 p = centered(in.uv, u.resolution);
    float t = u.time * 0.12;
    float3 palette[5] = {
        float3(0.98, 0.42, 0.48),
        float3(0.99, 0.72, 0.38),
        float3(0.40, 0.34, 0.96),
        float3(0.18, 0.78, 0.90),
        float3(0.82, 0.34, 0.86)
    };
    float3 col = float3(0.0);
    float total = 0.0;
    for (int i = 0; i < 5; i++) {
        float fi = float(i);
        float2 c = float2(0.65 * sin(t * (0.7 + 0.13 * fi) + fi * 2.1),
                          0.38 * cos(t * (0.5 + 0.11 * fi) + fi * 1.3));
        float d = length(p - c);
        float w = 1.0 / (0.015 + d * d * d);
        col += palette[i] * w;
        total += w;
    }
    col /= total;
    col += grain(in.uv, u.resolution, u.time);
    return float4(col, 1.0);
}

// ---------- Plasma ----------

fragment float4 ow_plasma(VOut in [[stage_in]], constant Uniforms& u [[buffer(0)]]) {
    float2 p = centered(in.uv, u.resolution) * 3.0;
    float t = u.time * 0.25;
    float v = sin(p.x + t)
        + sin(p.y * 1.3 - t * 0.8)
        + sin((p.x + p.y) * 0.7 + t * 1.2)
        + sin(length(p + float2(sin(t * 0.5), cos(t * 0.4)) * 2.0) * 1.5);
    float3 col = 0.5 + 0.5 * cos(v * 0.8 + float3(0.0, 2.1, 4.2) + t * 0.2);
    col *= 0.8;
    col += grain(in.uv, u.resolution, u.time);
    return float4(col, 1.0);
}

// ---------- Ocean waves ----------

fragment float4 ow_waves(VOut in [[stage_in]], constant Uniforms& u [[buffer(0)]]) {
    float2 uv = in.uv;
    float2 p = centered(uv, u.resolution);
    float t = u.time * 0.25;
    float3 col = mix(float3(0.98, 0.62, 0.45), float3(0.32, 0.36, 0.70), uv.y);
    for (int i = 5; i >= 0; i--) {
        float fi = float(i);
        float y = 0.12 + fi * 0.085
            + 0.035 * sin(p.x * (2.0 + fi * 0.6) + t * (1.0 + fi * 0.3) + fi)
            + 0.015 * sin(p.x * 7.0 - t * 2.0 + fi * 3.0);
        float inside = 1.0 - smoothstep(y - 0.003, y + 0.003, uv.y);
        float3 tint = mix(float3(0.05, 0.22, 0.45), float3(0.30, 0.45, 0.75), fi / 5.0);
        float shade = 0.75 + 0.25 * clamp(uv.y / y, 0.0, 1.0);
        col = mix(col, tint * shade, inside);
    }
    col += grain(uv, u.resolution, u.time);
    return float4(col, 1.0);
}

// ---------- Nebula ----------

fragment float4 ow_nebula(VOut in [[stage_in]], constant Uniforms& u [[buffer(0)]]) {
    float2 p = centered(in.uv, u.resolution) * 2.0;
    float t = u.time * 0.03;
    float2 q = float2(fbm(p + t), fbm(p + float2(5.2, 1.3) - t));
    float2 r = float2(fbm(p + 4.0 * q + float2(1.7, 9.2) + t * 2.0),
                      fbm(p + 4.0 * q + float2(8.3, 2.8) - t));
    float f = fbm(p + 4.0 * r);
    float3 col = mix(float3(0.04, 0.02, 0.10), float3(0.55, 0.14, 0.55), clamp(f * f * 2.2, 0.0, 1.0));
    col = mix(col, float3(0.10, 0.35, 0.75), clamp(length(q), 0.0, 1.0) * 0.55);
    col = mix(col, float3(0.98, 0.76, 0.55), clamp(r.x * r.x * 0.9, 0.0, 1.0) * f);
    col *= 0.45 + 0.7 * f;
    col += stars(in.uv, u.resolution, u.time, 0.003) * 0.8;
    col += grain(in.uv, u.resolution, u.time);
    return float4(col, 1.0);
}

// ---------- Lava ----------

fragment float4 ow_lava(VOut in [[stage_in]], constant Uniforms& u [[buffer(0)]]) {
    float2 p = centered(in.uv, u.resolution);
    float t = u.time * 0.08;
    float warp = fbm(p * 2.0 + float2(t, -t * 0.5));
    float f = fbm(p * 3.0 + float2(0.0, -t * 2.0) + warp * 1.5);
    float3 col = mix(float3(0.10, 0.0, 0.03), float3(0.95, 0.30, 0.05), smoothstep(0.35, 0.65, f));
    col = mix(col, float3(1.0, 0.85, 0.45), smoothstep(0.62, 0.82, f));
    col += grain(in.uv, u.resolution, u.time);
    return float4(col, 1.0);
}

// ---------- Synthwave ----------

fragment float4 ow_synthwave(VOut in [[stage_in]], constant Uniforms& u [[buffer(0)]]) {
    float2 uv = in.uv;
    float2 p = centered(uv, u.resolution);
    float horizon = 0.42;
    float3 col;
    if (uv.y > horizon) {
        float h = (uv.y - horizon) / (1.0 - horizon);
        col = mix(float3(0.95, 0.35, 0.55), float3(0.10, 0.03, 0.22), pow(h, 0.6));
        col += stars(uv, u.resolution, u.time, 0.002) * h;
        // Sun with horizontal cut lines.
        float2 sc = float2(p.x, uv.y - horizon - 0.16);
        float d = length(sc);
        float sun = 1.0 - smoothstep(0.165, 0.17, d);
        float cut = step(0.5, fract((uv.y - horizon) * 40.0 - u.time * 0.2)) + step(0.12, uv.y - horizon);
        float3 sunCol = mix(float3(1.0, 0.3, 0.5), float3(1.0, 0.85, 0.3), clamp((uv.y - horizon) / 0.33, 0.0, 1.0));
        col = mix(col, sunCol, sun * clamp(cut, 0.0, 1.0));
        col += sunCol * 0.25 * exp(-d * 6.0);
    } else {
        float depth = (horizon - uv.y) / horizon;          // 0 at horizon, 1 at bottom
        float z = 1.0 / max(depth, 0.02);
        float gx = p.x * z;
        float gz = z + u.time * 1.2;
        float lineX = abs(fract(gx * 0.5) - 0.5) / max(fwidth(gx * 0.5), 1e-4);
        float lineZ = abs(fract(gz * 0.5) - 0.5) / max(fwidth(gz * 0.5), 1e-4);
        float grid = 1.0 - clamp(min(lineX, lineZ) * 0.6, 0.0, 1.0);
        float fade = smoothstep(0.0, 0.35, depth);
        col = mix(float3(0.06, 0.01, 0.12), float3(0.15, 0.02, 0.20), depth);
        col += float3(0.95, 0.25, 0.85) * grid * fade;
        col += float3(0.9, 0.3, 0.6) * exp(-depth * 18.0) * 0.6;
    }
    col += grain(uv, u.resolution, u.time);
    return float4(col, 1.0);
}

// ---------- Silk ----------

fragment float4 ow_silk(VOut in [[stage_in]], constant Uniforms& u [[buffer(0)]]) {
    float2 p = centered(in.uv, u.resolution) * 2.0;
    float t = u.time * 0.1;
    float f = 0.0;
    for (int i = 1; i <= 4; i++) {
        float fi = float(i);
        p += float2(0.35 / fi * sin(fi * p.y + t + 0.3 * fi), 0.35 / fi * cos(fi * p.x + t * 0.7 + 0.5 * fi));
    }
    f = 0.5 + 0.5 * sin(p.x * 1.5 + p.y * 1.2);
    float3 col = mix(float3(0.06, 0.07, 0.10), float3(0.55, 0.60, 0.72), f * f);
    col += float3(0.95, 0.95, 1.0) * pow(f, 18.0) * 0.5;
    col += grain(in.uv, u.resolution, u.time);
    return float4(col, 1.0);
}
// ---------- Rain on glass ----------

fragment float4 ow_rain(VOut in [[stage_in]], constant Uniforms& u [[buffer(0)]]) {
    float2 uv = in.uv;
    float aspect = u.resolution.x / max(u.resolution.y, 1.0);
    float2 p = float2(uv.x * aspect, uv.y);
    float t = u.time;

    // Droplets sliding down the glass bend the light behind them.
    float2 offset = float2(0.0);
    float wet = 0.0;
    for (int layer = 0; layer < 2; layer++) {
        float fl = float(layer);
        float scale = layer == 0 ? 14.0 : 24.0;
        float2 g = p * float2(scale, scale * 0.5);
        float column = floor(g.x);
        float speed = 0.05 + 0.12 * hash21(float2(column, fl));
        g.y += t * speed + hash21(float2(column, 7.0 + fl)) * 10.0;
        float2 cell = fract(g) - 0.5;
        float row = floor(g.y);
        float present = step(0.55, hash21(float2(column, row + fl * 31.0)));
        float dist = length(float2(cell.x, cell.y * 2.0));
        float drop = (1.0 - smoothstep(0.16, 0.2, dist)) * present;
        offset += cell * drop * 0.06;
        wet += drop;
    }

    // Blurry city lights.
    float2 bp = uv + offset;
    float3 col = mix(float3(0.02, 0.03, 0.07), float3(0.08, 0.06, 0.13), bp.y);
    for (int i = 0; i < 24; i++) {
        float fi = float(i);
        float2 c = float2(hash21(float2(fi, 1.3)), hash21(float2(fi, 8.1)) * 0.75);
        c.x += 0.02 * sin(t * 0.08 + fi);
        float r = 0.03 + 0.06 * hash21(float2(fi, 4.4));
        float2 d = (bp - c) * float2(aspect, 1.0);
        float bokeh = 1.0 - smoothstep(r * 0.8, r, length(d));
        float3 tint = 0.5 + 0.5 * cos(6.2831 * (hash21(float2(fi, 2.2)) + float3(0.0, 0.33, 0.67)));
        col += tint * bokeh * 0.16 * (0.7 + 0.3 * sin(t * 0.4 + fi * 3.0));
    }
    col = col * (1.0 + wet * 0.35) + wet * 0.02;
    col += grain(uv, u.resolution, u.time);
    return float4(col, 1.0);
}

// ---------- Fireflies ----------

fragment float4 ow_fireflies(VOut in [[stage_in]], constant Uniforms& u [[buffer(0)]]) {
    float2 uv = in.uv;
    float aspect = u.resolution.x / max(u.resolution.y, 1.0);
    float t = u.time * 0.2;
    float3 col = mix(float3(0.01, 0.03, 0.02), float3(0.02, 0.06, 0.09), uv.y);
    for (int i = 0; i < 40; i++) {
        float fi = float(i);
        float2 base = float2(hash21(float2(fi, 3.1)), hash21(float2(fi, 5.7)) * 0.8);
        float2 pos = base + 0.06 * float2(sin(t * (1.0 + base.x) + fi), cos(t * (0.8 + base.y) + fi * 1.7));
        float2 d = (uv - pos) * float2(aspect, 1.0);
        float r2 = dot(d, d);
        float glow = exp(-r2 * 6000.0) + 0.0004 / (r2 + 0.002);
        float blink = 0.5 + 0.5 * sin(u.time * (0.8 + base.x * 1.5) + fi * 4.0);
        col += float3(0.85, 0.95, 0.35) * glow * blink * blink * 0.5;
    }
    float x = uv.x * aspect;
    float hill = 0.22 + 0.06 * sin(x * 2.5 + 1.0) + 0.025 * sin(x * 7.0 + 2.0);
    float ground = 1.0 - smoothstep(hill - 0.002, hill + 0.002, uv.y);
    col = mix(col, float3(0.004, 0.01, 0.008), ground);
    col += grain(uv, u.resolution, u.time);
    return float4(col, 1.0);
}

// ---------- Caustics ----------

fragment float4 ow_caustics(VOut in [[stage_in]], constant Uniforms& u [[buffer(0)]]) {
    float2 p = centered(in.uv, u.resolution) * 4.0;
    float t = u.time * 0.15;
    float2 w = p + float2(fbm(p + t), fbm(p - t + 3.1)) * 1.5;
    float n1 = abs(sin(w.x * 3.0 + t * 2.0) + sin(w.y * 3.0 - t * 1.7));
    float n2 = abs(sin((w.x + w.y) * 2.3 - t * 1.3) + sin((w.x - w.y) * 2.7 + t));
    float caustic = pow(clamp(1.0 - min(n1, n2) * 0.6, 0.0, 1.0), 6.0);
    float3 col = mix(float3(0.0, 0.08, 0.18), float3(0.0, 0.33, 0.48), in.uv.y);
    col += float3(0.6, 0.9, 1.0) * caustic * 0.55;
    float shaft = fbm(float2(p.x * 0.8 + p.y * 0.3, t));
    col += float3(0.2, 0.35, 0.4) * shaft * shaft * shaft * in.uv.y;
    col += grain(in.uv, u.resolution, u.time);
    return float4(col, 1.0);
}

// ---------- Warp (starfield) ----------

fragment float4 ow_warp(VOut in [[stage_in]], constant Uniforms& u [[buffer(0)]]) {
    float2 p = centered(in.uv, u.resolution);
    float t = u.time * 0.06;
    float3 col = float3(0.0, 0.0, 0.02) + float3(0.06, 0.02, 0.09) * fbm(p * 2.0 + t);
    for (int layer = 0; layer < 4; layer++) {
        float fl = float(layer);
        float depth = fract(fl * 0.25 + t);
        float scale = mix(24.0, 1.5, depth);
        float fade = smoothstep(0.0, 0.3, depth) * (1.0 - smoothstep(0.85, 1.0, depth));
        float2 g = p * scale + fl * 17.0;
        float2 id = floor(g);
        float2 f = fract(g) - 0.5;
        float h = hash21(id + fl * 3.7);
        float2 jitter = float2(hash21(id + 1.3), hash21(id + 5.9)) - 0.5;
        float d = length(f - jitter * 0.6);
        float size = 0.03 + 0.05 * h;
        float star = (1.0 - smoothstep(0.0, size, d)) * step(0.5, h);
        float3 tint = mix(float3(0.7, 0.8, 1.0), float3(1.0, 0.85, 0.7), h);
        col += tint * star * fade * 1.4;
    }
    col += grain(in.uv, u.resolution, u.time);
    return float4(col, 1.0);
}

// ---------- Topography ----------

fragment float4 ow_topography(VOut in [[stage_in]], constant Uniforms& u [[buffer(0)]]) {
    float2 p = centered(in.uv, u.resolution) * 3.0;
    float t = u.time * 0.03;
    float h = fbm(p + float2(t, -t * 0.7)) + 0.5 * fbm(p * 2.0 - t);
    float levels = h * 14.0;
    float d = abs(fract(levels + 0.5) - 0.5);
    float line = 1.0 - smoothstep(0.0, max(fwidth(levels), 1e-4) * 1.2, d);
    float3 col = mix(float3(0.06, 0.07, 0.09), float3(0.10, 0.12, 0.16), h);
    col += float3(0.35, 0.75, 0.65) * line * 0.55;
    col += grain(in.uv, u.resolution, u.time);
    return float4(col, 1.0);
}

// ---------- Clouds ----------

fragment float4 ow_clouds(VOut in [[stage_in]], constant Uniforms& u [[buffer(0)]]) {
    float2 uv = in.uv;
    float2 p = centered(uv, u.resolution);
    float t = u.time * 0.02;
    float3 sky = mix(float3(0.98, 0.70, 0.55), float3(0.32, 0.52, 0.85), smoothstep(0.0, 1.0, uv.y));
    float c = fbm(float2(p.x * 2.0 + t * 3.0, p.y * 4.0) + fbm(p * 3.0 + t));
    c = smoothstep(0.45, 0.8, c);
    float3 cloud = mix(float3(1.0, 0.92, 0.88), float3(0.95, 0.62, 0.58), 1.0 - uv.y);
    float3 col = mix(sky, cloud, c * 0.85);
    col += grain(uv, u.resolution, u.time);
    return float4(col, 1.0);
}
// END METAL
"""
}
