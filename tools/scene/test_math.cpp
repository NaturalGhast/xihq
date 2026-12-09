// tools/scene/test_math.cpp: checks scene_math.h (run by build.bat before the DLL is built).
#include <cmath>
#include <cstdio>
#include "scene_math.h"

static int fails = 0;
#define CHECK(c) do { if (!(c)) { std::printf("FAIL %s:%d %s\n", __FILE__, __LINE__, #c); ++fails; } } while (0)

static bool near(float a, float b, float e = 1e-4f) { return std::fabs(a - b) <= e; }

int main() {
    // identity view, a simple projection: z' = z - 1 (near plane at z = 1), w = z
    xs::Mat id = {};
    for (int i = 0; i < 4; ++i) id.m[i][i] = 1;
    xs::Mat p = {};
    p.m[0][0] = 1; p.m[1][1] = 1; p.m[2][2] = 1; p.m[3][2] = -1; p.m[2][3] = 1;
    xs::Mat vp = xs::mul(id, p);
    CHECK(near(vp.m[3][2], -1) && near(vp.m[2][3], 1));

    // a point straight ahead at z = 2: the middle of a 200x100 viewport, depth 0.5, rhw 0.5
    xs::ClipV c = xs::toClip(vp, 0, 0, 2, 0xFF00FF00, 0.25f, 0.75f);
    xs::ScreenV s;
    CHECK(xs::toScreen(c, 0, 0, 200, 100, s));
    CHECK(near(s.x, 100) && near(s.y, 50) && near(s.z, 0.5f) && near(s.rhw, 0.5f));
    CHECK(s.c == 0xFF00FF00 && near(s.u, 0.25f) && near(s.v, 0.75f));
    // up is up on the screen (y = 1 at z = 2: half way up)
    CHECK(xs::toScreen(xs::toClip(vp, 0, 1, 2, 0, 0, 0), 0, 0, 200, 100, s) && near(s.y, 25));

    // all in front: kept whole
    xs::ClipV in[3] = { xs::toClip(vp, 0, 0, 2, 0, 0, 0), xs::toClip(vp, 1, 0, 3, 0, 0, 0), xs::toClip(vp, 0, 1, 4, 0, 0, 0) };
    xs::ClipV out[4];
    CHECK(xs::clipNear(in, out) == 3);
    // all behind the near plane: nothing
    xs::ClipV back[3] = { xs::toClip(vp, 0, 0, 0.5f, 0, 0, 0), xs::toClip(vp, 1, 0, 0.2f, 0, 0, 0), xs::toClip(vp, 0, 1, -3, 0, 0, 0) };
    CHECK(xs::clipNear(back, out) == 0);
    // one corner behind: a quad, cut on the near plane (z' = 0), colour and texture place between
    xs::ClipV one[3] = { xs::toClip(vp, 0, 0, 3, 0xFF000000, 0, 0), xs::toClip(vp, 2, 0, 3, 0xFF000000, 1, 0),
        xs::toClip(vp, 0, 0, -1, 0x00000000, 0, 1) };
    int n = xs::clipNear(one, out);
    CHECK(n == 4);
    for (int k = 0; k < n; ++k) {
        CHECK(out[k].z >= -1e-5f);
        CHECK(xs::toScreen(out[k], 0, 0, 200, 100, s));
    }
    // the cut from (0,0,3) to (0,0,-1) is at z = 1: half way, alpha half, v half
    CHECK(near(out[3].z, 0, 1e-5f) && near(out[3].w, 1) && near(out[3].v, 0.5f));
    CHECK(((out[3].c >> 24) & 0xFF) == 128);
    // two corners behind: a smaller triangle
    xs::ClipV two[3] = { xs::toClip(vp, 0, 0, 3, 0, 0, 0), xs::toClip(vp, 2, 0, -1, 0, 0, 0), xs::toClip(vp, 0, 2, -1, 0, 0, 0) };
    CHECK(xs::clipNear(two, out) == 3);

    // colour between: per channel
    CHECK(xs::lerpColour(0x00000000, 0xFFFFFFFF, 0.5f) == 0x80808080);
    CHECK(xs::lerpColour(0x10203040, 0x10203040, 0.3f) == 0x10203040);

    std::printf(fails ? "scene maths: %d failed\n" : "scene maths: all passed\n", fails);
    return fails ? 1 : 0;
}
