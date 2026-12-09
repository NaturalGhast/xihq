// ringtest.dll - XIHQ debug test, never in a release (it lives in modules/testdrive, left out of the zips).
//
// One flat ring round the target, drawn inside the game's own scene draw while its depth buffer is still bound,
// to see whether walls and terrain can hide it (XIHQ's markers are drawn after the scene, over everything).
// Loaded from Lua (modules/testdrive/ringtest.lua) with LuaJIT's ffi.load: no Ashita plugin.
//
// The approach follows TargetRing's (https://github.com/Broguypal/Addons/tree/main/TargetRing, SceneHook):
// draw_scene's 9-byte prologue replaced by jmp [ptr] + 3 nops with the displaced bytes in a trampoline; inside,
// ZENABLE on, LESSEQUAL, no z-write, additive; pre-transformed vertices with their own z and rhw from the
// game's view and projection. TargetRing: Copyright (c) Broguypal, BSD 3-Clause License.
//
// Unlike SceneHook, the patch's stub lives in a page of its own that is never freed, and it only calls into
// this DLL through a pointer in that page: off (or unloaded) the pointer is null and draw_scene runs as before.
// A later load finds the page again by its mark and uses it.

#include <windows.h>
#include <d3d8.h>
#include <cmath>
#include <cstddef>
#include <cstdint>
#include <cstdio>
#include <cstring>

namespace {

// draw_scene: push esi / mov esi,ecx / mov eax,[esi+0xD50]  (the 9 bytes moved)
//             mov dword ptr [esi+0xD48],0                    (kept: finds it again once patched)
constexpr unsigned char kSig[19] = { 0x56, 0x8B, 0xF1, 0x8B, 0x86, 0x50, 0x0D, 0x00, 0x00,
    0xC7, 0x86, 0x48, 0x0D, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00 };
constexpr size_t kPro = 9;
constexpr char kMark[8] = { 'X', 'I', 'H', 'Q', 'R', 'T', '1', 0 };

typedef void(__cdecl* DrawFn)(void* renderer);

struct Page {
    void* owner;                 // +0x00 draw_scene jumps through this: always &stub
    DrawFn volatile cb;          // +0x04 the ring's draw, or null
    char mark[8];                // +0x08
    unsigned char tramp[24];     // +0x10 the moved prologue, then jmp back to draw_scene+9
    unsigned char pad[8];
    unsigned char stub[32];      // +0x30
};
static_assert(offsetof(Page, cb) == 4 && offsetof(Page, tramp) == 0x10 && offsetof(Page, stub) == 0x30, "page");

Page* g_page = nullptr;
unsigned char* g_site = nullptr;
IDirect3DDevice8* g_dev = nullptr;
char g_hook[160] = "not started";
volatile LONG g_inflight = 0;

// what Lua feeds each frame
volatile bool g_on = false, g_have = false, g_depth = true;
volatile float g_x = 0, g_y = 0, g_z = 0, g_r = 1.0f;

// what the log gets
unsigned long g_calls = 0, g_drawn = 0, g_faults = 0, g_skipped = 0;
unsigned long g_lastCalls = 0;
LARGE_INTEGER g_freq, g_lastT;
double g_costSum = 0, g_costMax = 0;
unsigned long g_costN = 0;
HRESULT g_lastHr = 0;
bool g_first = true;
char g_first_info[200] = "no frame drawn yet";

bool readable(const void* p, size_t n) {
    MEMORY_BASIC_INFORMATION mbi;
    if (!VirtualQuery(p, &mbi, sizeof(mbi)) || mbi.State != MEM_COMMIT) return false;
    if (mbi.Protect & (PAGE_NOACCESS | PAGE_GUARD)) return false;
    return (const char*)p + n <= (const char*)mbi.BaseAddress + mbi.RegionSize;
}

// the one place in FFXiMain's code that is draw_scene, as it was or as patched (patched: its page)
unsigned char* find_site(int& found, Page*& page, bool& foreign) {
    found = 0; page = nullptr; foreign = false;
    HMODULE mod = GetModuleHandleA("FFXiMain.dll");
    if (!mod) return nullptr;
    auto* dos = (IMAGE_DOS_HEADER*)mod;
    auto* nt = (IMAGE_NT_HEADERS*)((unsigned char*)mod + dos->e_lfanew);
    auto* sec = IMAGE_FIRST_SECTION(nt);
    unsigned char* hit = nullptr;
    for (int s = 0; s < nt->FileHeader.NumberOfSections; ++s) {
        if (!(sec[s].Characteristics & IMAGE_SCN_MEM_EXECUTE)) continue;
        unsigned char* a = (unsigned char*)mod + sec[s].VirtualAddress;
        size_t n = sec[s].Misc.VirtualSize;
        if (n < sizeof(kSig) || !readable(a, n)) continue;
        for (size_t i = 0; i + sizeof(kSig) <= n; ++i) {
            unsigned char* p = a + i;
            if (memcmp(p + kPro, kSig + kPro, sizeof(kSig) - kPro) != 0) continue;
            bool orig = memcmp(p, kSig, kPro) == 0;
            bool patched = p[0] == 0xFF && p[1] == 0x25 && p[6] == 0x90 && p[7] == 0x90 && p[8] == 0x90;
            if (!orig && !patched) continue;
            ++found;
            hit = p;
        }
    }
    if (found != 1) return nullptr;
    if (hit[0] == 0xFF) {
        auto* owner = *(void***)(hit + 2);
        auto* pg = (Page*)owner;
        if (readable(pg, sizeof(Page)) && memcmp(pg->mark, kMark, sizeof(kMark)) == 0) page = pg;
        else foreign = true;
    }
    return hit;
}

void write_stub(Page* pg) {
    unsigned char* s = pg->stub;
    size_t k = 0;
    auto rel = [&](unsigned char* to) {
        int32_t d = (int32_t)(to - (s + k + 4));
        memcpy(s + k, &d, 4); k += 4;
    };
    s[k++] = 0x51;                                   // push ecx            (the renderer)
    s[k++] = 0xE8; rel(pg->tramp);                   // call trampoline     (draw_scene as it was)
    s[k++] = 0x59;                                   // pop ecx
    s[k++] = 0x50;                                   // push eax            (its result, kept)
    s[k++] = 0x8B; s[k++] = 0x15;                    // mov edx, [&cb]
    { void* a = (void*)&pg->cb; memcpy(s + k, &a, 4); k += 4; }
    s[k++] = 0x85; s[k++] = 0xD2;                    // test edx, edx
    s[k++] = 0x74; s[k++] = 0x06;                    // jz +6
    s[k++] = 0x51;                                   // push ecx
    s[k++] = 0xFF; s[k++] = 0xD2;                    // call edx
    s[k++] = 0x83; s[k++] = 0xC4; s[k++] = 0x04;     // add esp, 4
    s[k++] = 0x58;                                   // pop eax
    s[k++] = 0xC3;                                   // ret
}

int install() {
    if (g_page) return 1;
    int found; Page* pg; bool foreign;
    unsigned char* site = find_site(found, pg, foreign);
    if (!site) {
        snprintf(g_hook, sizeof(g_hook), found == 0 ? "draw_scene not found (this game build differs)"
            : "draw_scene found %d times (unsure which: left alone)", found);
        return 0;
    }
    if (foreign) {
        snprintf(g_hook, sizeof(g_hook), "draw_scene already patched by something else at %p (left alone)", site);
        return -1;
    }
    if (pg) {
        g_page = pg; g_site = site;
        snprintf(g_hook, sizeof(g_hook), "draw_scene at %p, hooked earlier (page %p reused)", site, pg);
        return 1;
    }
    pg = (Page*)VirtualAlloc(nullptr, 4096, MEM_COMMIT | MEM_RESERVE, PAGE_EXECUTE_READWRITE);
    if (!pg) { snprintf(g_hook, sizeof(g_hook), "VirtualAlloc failed"); return -2; }
    memset(pg, 0xCC, sizeof(Page));
    pg->cb = nullptr;
    memcpy(pg->mark, kMark, sizeof(kMark));
    memcpy(pg->tramp, site, kPro);
    pg->tramp[kPro] = 0xE9;
    int32_t back = (int32_t)((site + kPro) - (pg->tramp + kPro + 5));
    memcpy(pg->tramp + kPro + 1, &back, 4);
    write_stub(pg);
    pg->owner = pg->stub;
    FlushInstructionCache(GetCurrentProcess(), pg, sizeof(Page));
    MemoryBarrier();
    DWORD old = 0;
    if (!VirtualProtect(site, kPro, PAGE_EXECUTE_READWRITE, &old)) {
        VirtualFree(pg, 0, MEM_RELEASE);
        snprintf(g_hook, sizeof(g_hook), "VirtualProtect failed");
        return -2;
    }
    unsigned char patch[kPro] = { 0xFF, 0x25, 0, 0, 0, 0, 0x90, 0x90, 0x90 };
    void** slot = &pg->owner;
    memcpy(patch + 2, &slot, 4);
    memcpy(site, patch, kPro);
    VirtualProtect(site, kPro, old, &old);
    FlushInstructionCache(GetCurrentProcess(), site, kPro);
    g_page = pg; g_site = site;
    snprintf(g_hook, sizeof(g_hook), "draw_scene at %p hooked (page %p)", site, pg);
    return 1;
}

struct V { float x, y, z, rhw; DWORD c; };
constexpr DWORD kFvf = D3DFVF_XYZRHW | D3DFVF_DIFFUSE;
constexpr int kSeg = 64;
V g_v[kSeg * 6 * 2];

D3DMATRIX g_vp;
D3DVIEWPORT8 g_port;

bool project(float x, float y, float z, V& o, DWORD c) {
    const D3DMATRIX& m = g_vp;
    float cx = x * m._11 + y * m._21 + z * m._31 + m._41;
    float cy = x * m._12 + y * m._22 + z * m._32 + m._42;
    float cz = x * m._13 + y * m._23 + z * m._33 + m._43;
    float cw = x * m._14 + y * m._24 + z * m._34 + m._44;
    if (cw <= 0.0001f) return false;
    float nx = cx / cw, ny = cy / cw;
    if (nx < -4 || nx > 4 || ny < -4 || ny > 4) return false;
    o.x = g_port.X + (nx + 1) * g_port.Width * 0.5f;
    o.y = g_port.Y + (1 - ny) * g_port.Height * 0.5f;
    float d = cz / cw;
    o.z = d < 0 ? 0 : (d > 1 ? 1 : d);
    o.rhw = 1 / cw;
    o.c = c;
    return true;
}

int band(int at, float x, float y, float z, float r0, float r1, DWORD c0, DWORD c1) {
    const float tau = 6.2831853f;
    for (int i = 0; i < kSeg; ++i) {
        float a0 = tau * i / kSeg, a1 = tau * (i + 1) / kSeg;
        V q[4];
        if (!project(x + r0 * cosf(a0), y, z + r0 * sinf(a0), q[0], c0)) continue;
        if (!project(x + r1 * cosf(a0), y, z + r1 * sinf(a0), q[1], c1)) continue;
        if (!project(x + r1 * cosf(a1), y, z + r1 * sinf(a1), q[2], c1)) continue;
        if (!project(x + r0 * cosf(a1), y, z + r0 * sinf(a1), q[3], c0)) continue;
        g_v[at++] = q[0]; g_v[at++] = q[1]; g_v[at++] = q[2];
        g_v[at++] = q[0]; g_v[at++] = q[2]; g_v[at++] = q[3];
    }
    return at;
}

void draw_ring() {
    IDirect3DDevice8* d = g_dev;
    D3DMATRIX view, proj;
    if (FAILED(d->GetTransform(D3DTS_VIEW, &view)) || FAILED(d->GetTransform(D3DTS_PROJECTION, &proj))
        || FAILED(d->GetViewport(&g_port))) { ++g_skipped; return; }
    for (int r = 0; r < 4; ++r)
        for (int c = 0; c < 4; ++c) {
            float s = 0;
            for (int k = 0; k < 4; ++k) s += view.m[r][k] * proj.m[k][c];
            g_vp.m[r][c] = s;
        }

    if (g_first) {
        g_first = false;
        DWORD z = 0;
        d->GetRenderState(D3DRS_ZENABLE, &z);
        IDirect3DSurface8* ds = nullptr;
        HRESULT hr = d->GetDepthStencilSurface(&ds);
        D3DSURFACE_DESC dd = {};
        if (SUCCEEDED(hr) && ds) { ds->GetDesc(&dd); ds->Release(); }
        snprintf(g_first_info, sizeof(g_first_info),
            "first frame: ZENABLE was %lu, depth surface %s (%ux%u format %d), viewport %lux%lu",
            z, ds ? "bound" : "none", dd.Width, dd.Height, (int)dd.Format, g_port.Width, g_port.Height);
    }

    float x = g_x, y = g_y - 0.06f, z = g_z, r = g_r;   // a little over the ground (height is negative up)
    int n = 0;
    n = band(n, x, y, z, r - 0.18f, r - 0.05f, 0x00FF8020, 0x90FF8020);   // soft inner edge
    n = band(n, x, y, z, r - 0.05f, r + 0.05f, 0xF0FFB040, 0xF0FFB040);   // bright band
    if (n == 0) { ++g_skipped; return; }

    DWORD sAlpha, sSrc, sDst, sZ, sZf, sZw, sLight, sCull, sFog, sAtest, sStencil, sCw, sShader;
    DWORD sCop, sCa1, sAop, sAa1, sCop1;
    IDirect3DBaseTexture8* sTex = nullptr;
    d->GetRenderState(D3DRS_ALPHABLENDENABLE, &sAlpha);
    d->GetRenderState(D3DRS_SRCBLEND, &sSrc);
    d->GetRenderState(D3DRS_DESTBLEND, &sDst);
    d->GetRenderState(D3DRS_ZENABLE, &sZ);
    d->GetRenderState(D3DRS_ZFUNC, &sZf);
    d->GetRenderState(D3DRS_ZWRITEENABLE, &sZw);
    d->GetRenderState(D3DRS_LIGHTING, &sLight);
    d->GetRenderState(D3DRS_CULLMODE, &sCull);
    d->GetRenderState(D3DRS_FOGENABLE, &sFog);
    d->GetRenderState(D3DRS_ALPHATESTENABLE, &sAtest);
    d->GetRenderState(D3DRS_STENCILENABLE, &sStencil);
    d->GetRenderState(D3DRS_COLORWRITEENABLE, &sCw);
    d->GetVertexShader(&sShader);
    d->GetTextureStageState(0, D3DTSS_COLOROP, &sCop);
    d->GetTextureStageState(0, D3DTSS_COLORARG1, &sCa1);
    d->GetTextureStageState(0, D3DTSS_ALPHAOP, &sAop);
    d->GetTextureStageState(0, D3DTSS_ALPHAARG1, &sAa1);
    d->GetTextureStageState(1, D3DTSS_COLOROP, &sCop1);
    d->GetTexture(0, &sTex);

    d->SetTexture(0, nullptr);
    d->SetTextureStageState(0, D3DTSS_COLOROP, D3DTOP_SELECTARG1);
    d->SetTextureStageState(0, D3DTSS_COLORARG1, D3DTA_DIFFUSE);
    d->SetTextureStageState(0, D3DTSS_ALPHAOP, D3DTOP_SELECTARG1);
    d->SetTextureStageState(0, D3DTSS_ALPHAARG1, D3DTA_DIFFUSE);
    d->SetTextureStageState(1, D3DTSS_COLOROP, D3DTOP_DISABLE);
    d->SetRenderState(D3DRS_ALPHABLENDENABLE, TRUE);
    d->SetRenderState(D3DRS_SRCBLEND, D3DBLEND_SRCALPHA);
    d->SetRenderState(D3DRS_DESTBLEND, D3DBLEND_ONE);
    d->SetRenderState(D3DRS_ZENABLE, g_depth ? D3DZB_TRUE : D3DZB_FALSE);
    d->SetRenderState(D3DRS_ZFUNC, D3DCMP_LESSEQUAL);
    d->SetRenderState(D3DRS_ZWRITEENABLE, FALSE);
    d->SetRenderState(D3DRS_LIGHTING, FALSE);
    d->SetRenderState(D3DRS_CULLMODE, D3DCULL_NONE);
    d->SetRenderState(D3DRS_FOGENABLE, FALSE);
    d->SetRenderState(D3DRS_ALPHATESTENABLE, FALSE);
    d->SetRenderState(D3DRS_STENCILENABLE, FALSE);
    d->SetRenderState(D3DRS_COLORWRITEENABLE, 0xF);
    d->SetVertexShader(kFvf);

    g_lastHr = d->DrawPrimitiveUP(D3DPT_TRIANGLELIST, n / 3, g_v, sizeof(V));
    if (SUCCEEDED(g_lastHr)) ++g_drawn;

    d->SetVertexShader(sShader);
    d->SetRenderState(D3DRS_COLORWRITEENABLE, sCw);
    d->SetRenderState(D3DRS_STENCILENABLE, sStencil);
    d->SetRenderState(D3DRS_ALPHATESTENABLE, sAtest);
    d->SetRenderState(D3DRS_FOGENABLE, sFog);
    d->SetRenderState(D3DRS_CULLMODE, sCull);
    d->SetRenderState(D3DRS_LIGHTING, sLight);
    d->SetRenderState(D3DRS_ZWRITEENABLE, sZw);
    d->SetRenderState(D3DRS_ZFUNC, sZf);
    d->SetRenderState(D3DRS_ZENABLE, sZ);
    d->SetRenderState(D3DRS_DESTBLEND, sDst);
    d->SetRenderState(D3DRS_SRCBLEND, sSrc);
    d->SetRenderState(D3DRS_ALPHABLENDENABLE, sAlpha);
    d->SetTextureStageState(1, D3DTSS_COLOROP, sCop1);
    d->SetTextureStageState(0, D3DTSS_ALPHAARG1, sAa1);
    d->SetTextureStageState(0, D3DTSS_ALPHAOP, sAop);
    d->SetTextureStageState(0, D3DTSS_COLORARG1, sCa1);
    d->SetTextureStageState(0, D3DTSS_COLOROP, sCop);
    d->SetTexture(0, sTex);
    if (sTex) sTex->Release();
}

void draw_guarded() {
    __try { draw_ring(); }
    __except (EXCEPTION_EXECUTE_HANDLER) {
        ++g_faults;
        if (g_faults >= 3 && g_page) g_page->cb = nullptr;   // stop: never a crash
    }
}

void __cdecl scene(void* renderer) {
    (void)renderer;
    InterlockedIncrement(&g_inflight);
    ++g_calls;
    if (g_on && g_have && g_dev) {
        LARGE_INTEGER t0, t1;
        QueryPerformanceCounter(&t0);
        draw_guarded();
        QueryPerformanceCounter(&t1);
        double ms = (t1.QuadPart - t0.QuadPart) * 1000.0 / g_freq.QuadPart;
        g_costSum += ms; ++g_costN;
        if (ms > g_costMax) g_costMax = ms;
    }
    InterlockedDecrement(&g_inflight);
}

}   // namespace

extern "C" {

// 1: hooked, the ring drawn while on; 0: draw_scene not found; -1: someone else's patch there; -2: failed.
__declspec(dllexport) int __cdecl rt_start(void* device) {
    QueryPerformanceFrequency(&g_freq);
    QueryPerformanceCounter(&g_lastT);
    g_lastCalls = g_calls;
    g_dev = (IDirect3DDevice8*)device;
    int r = install();
    if (r == 1) { g_first = true; g_on = true; g_page->cb = &scene; }
    return r;
}

__declspec(dllexport) void __cdecl rt_stop() {
    g_on = false;
    if (g_page) g_page->cb = nullptr;
    for (int i = 0; i < 1000 && InterlockedCompareExchange(&g_inflight, 0, 0) != 0; ++i) Sleep(1);
}

__declspec(dllexport) void __cdecl rt_set(int have, float x, float y, float z, float r) {
    g_x = x; g_y = y; g_z = z; g_r = r;
    g_have = have != 0;
}

__declspec(dllexport) void __cdecl rt_depth(int on) { g_depth = on != 0; }

// one line for the log; the rates and the cost since the last call
__declspec(dllexport) int __cdecl rt_status(char* buf, int len) {
    LARGE_INTEGER now;
    QueryPerformanceCounter(&now);
    double secs = g_freq.QuadPart ? (now.QuadPart - g_lastT.QuadPart) / (double)g_freq.QuadPart : 0;
    double rate = secs > 0 ? (g_calls - g_lastCalls) / secs : 0;
    int n = snprintf(buf, len,
        "%s; device %p; %s; scene draws %lu (%.1f/s), rings drawn %lu, skipped %lu, faults %lu, last draw hr %08lX; "
        "cost %.3f ms avg, %.3f ms max over %lu; depth test %s",
        g_hook, (void*)g_dev, g_first_info, g_calls, rate, g_drawn, g_skipped, g_faults, (unsigned long)g_lastHr,
        g_costN ? g_costSum / g_costN : 0.0, g_costMax, g_costN, g_depth ? "on" : "off");
    g_lastT = now; g_lastCalls = g_calls;
    g_costSum = 0; g_costMax = 0; g_costN = 0;
    return n;
}

}   // extern "C"

BOOL WINAPI DllMain(HINSTANCE, DWORD reason, LPVOID) {
    if (reason == DLL_PROCESS_DETACH && g_page) g_page->cb = nullptr;   // the stub stays, calling nothing
    return TRUE;
}
