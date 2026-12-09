// xihq_scene: the maths, apart so a test can check it without the game (tools/scene/test_math.cpp).
#pragma once
#include <cstdint>

namespace xs {

struct Mat { float m[4][4]; };

// a point in clip space, with its colour and texture place
struct ClipV { float x, y, z, w; uint32_t c; float u, v; };

// a point on the screen, as Direct3D draws it (XYZRHW | DIFFUSE | TEX1)
struct ScreenV { float x, y, z, rhw; uint32_t c; float u, v; };

inline Mat mul(const Mat& a, const Mat& b) {
    Mat r;
    for (int i = 0; i < 4; ++i)
        for (int j = 0; j < 4; ++j) {
            float s = 0;
            for (int k = 0; k < 4; ++k) s += a.m[i][k] * b.m[k][j];
            r.m[i][j] = s;
        }
    return r;
}

// (x, y, z, 1) times m: Direct3D's row vectors
inline ClipV toClip(const Mat& m, float x, float y, float z, uint32_t c, float u, float v) {
    ClipV o;
    o.x = x * m.m[0][0] + y * m.m[1][0] + z * m.m[2][0] + m.m[3][0];
    o.y = x * m.m[0][1] + y * m.m[1][1] + z * m.m[2][1] + m.m[3][1];
    o.z = x * m.m[0][2] + y * m.m[1][2] + z * m.m[2][2] + m.m[3][2];
    o.w = x * m.m[0][3] + y * m.m[1][3] + z * m.m[2][3] + m.m[3][3];
    o.c = c; o.u = u; o.v = v;
    return o;
}

inline uint32_t lerpColour(uint32_t a, uint32_t b, float t) {
    uint32_t r = 0;
    for (int s = 0; s < 32; s += 8) {
        float ca = (float)((a >> s) & 0xFF), cb = (float)((b >> s) & 0xFF);
        int v = (int)(ca + (cb - ca) * t + 0.5f);
        if (v < 0) v = 0; else if (v > 255) v = 255;
        r |= (uint32_t)v << s;
    }
    return r;
}

inline ClipV lerp(const ClipV& a, const ClipV& b, float t) {
    ClipV o;
    o.x = a.x + (b.x - a.x) * t; o.y = a.y + (b.y - a.y) * t;
    o.z = a.z + (b.z - a.z) * t; o.w = a.w + (b.w - a.w) * t;
    o.u = a.u + (b.u - a.u) * t; o.v = a.v + (b.v - a.v) * t;
    o.c = lerpColour(a.c, b.c, t);
    return o;
}

// The part of a triangle in front of the near plane (z >= 0 in Direct3D's clip space): 0, 3 or 4 points.
inline int clipNear(const ClipV in[3], ClipV out[4]) {
    int n = 0;
    for (int i = 0; i < 3; ++i) {
        const ClipV& a = in[i];
        const ClipV& b = in[(i + 1) % 3];
        bool ina = a.z >= 0, inb = b.z >= 0;
        if (ina) out[n++] = a;
        if (ina != inb) out[n++] = lerp(a, b, a.z / (a.z - b.z));
    }
    return n;
}

// onto the viewport (x0, y0, w, h); false when too close to the eye to divide
inline bool toScreen(const ClipV& c, float x0, float y0, float w, float h, ScreenV& o) {
    if (c.w <= 1e-5f) return false;
    float iw = 1.0f / c.w;
    o.x = x0 + (c.x * iw + 1) * w * 0.5f;
    o.y = y0 + (1 - c.y * iw) * h * 0.5f;
    float d = c.z * iw;
    o.z = d < 0 ? 0 : (d > 1 ? 1 : d);
    o.rhw = iw;
    o.c = c.c; o.u = c.u; o.v = c.v;
    return true;
}

}   // namespace xs
