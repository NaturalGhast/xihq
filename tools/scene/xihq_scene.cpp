// xihq_scene.dll - XIHQ: shapes drawn inside the game's own scene draw, while its depth buffer is still bound, so
// walls and terrain hide them as they hide the game's own. Loaded from Lua (lib/scene.lua) with LuaJIT's ffi.load:
// no Ashita plugin. Lua hands it triangles in the world each frame; it draws them in the next scene pass, with
// the game's own view and projection, and reports how it went. Whenever anything is wrong it draws nothing, and
// XIHQ draws as before (over the screen).
//
// The approach follows TargetRing's (https://github.com/Broguypal/Addons/tree/main/TargetRing, SceneHook):
// draw_scene's 9-byte prologue replaced by jmp [ptr] + 3 nops with the displaced bytes in a trampoline; inside,
// ZENABLE on, LESSEQUAL, no z-write; pre-transformed vertices with their own z and rhw; a target's place read
// from its model's own (+0x34). TargetRing: Copyright (c) Broguypal, BSD 3-Clause License.
//
// Unlike SceneHook, the patch's stub sits in pages of its own that are never freed, and it calls into this DLL
// only through a pointer in them: off (or unloaded) that pointer is null and draw_scene runs just as before. The
// code page is execute-read once written (never writable and executable at once); the pointers sit in a
// read-write page of their own. A later load finds the pages again by their mark.

#include <windows.h>
#include <d3d8.h>
#include <cmath>
#include <cstddef>
#include <cstdint>
#include <cstdio>
#include <cstring>

#include "scene_math.h"

namespace {

// draw_scene: push esi / mov esi,ecx / mov eax,[esi+0xD50]  (the 9 bytes moved)
//             mov dword ptr [esi+0xD48],0                    (kept: finds it again once patched)
constexpr unsigned char kSig[19] = { 0x56, 0x8B, 0xF1, 0x8B, 0x86, 0x50, 0x0D, 0x00, 0x00,
    0xC7, 0x86, 0x48, 0x0D, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00 };
constexpr size_t kPro = 9;
constexpr char kMark[8] = { 'X', 'I', 'H', 'Q', 'S', 'C', '1', 0 };
constexpr char kMarkTest[8] = { 'X', 'I', 'H', 'Q', 'R', 'T', '1', 0 };   // the ring test's (same first 16 bytes)

typedef void(__cdecl* DrawFn)(void* renderer);

struct Data {                    // read-write, never freed
    void* owner;                 // +0x00 draw_scene jumps through this: always the stub
    DrawFn volatile cb;          // +0x04 our draw, or null
    char mark[8];                // +0x08
    void* code;                  // +0x10 the code page
};
static_assert(offsetof(Data, cb) == 4 && offsetof(Data, mark) == 8, "data");
constexpr size_t kTramp = 0x00, kStub = 0x20;   // in the code page

enum Hook { HOOK_NONE = 0, HOOK_ON = 1, HOOK_FOREIGN = -1, HOOK_FAILED = -2, HOOK_NOT_FOUND = -3, HOOK_FAULTS = -4 };

Data* g_data = nullptr;
unsigned char* g_site = nullptr;
IDirect3DDevice8* g_dev = nullptr;
volatile int g_hook = HOOK_NONE;
char g_hookText[160] = "not started";
volatile LONG g_inflight = 0;

// ---------------------------------------------------------------- what Lua hands over

#pragma pack(push, 4)
struct XsVert { float x, y, z; uint32_t c; float u, v; };   // world (Direct3D order: x east, y height, z north)
struct XsBatch {
    uint32_t tex;                // IDirect3DBaseTexture8*, 0: plain colour
    uint32_t actor;              // its model (+0x34 read live), 0: none
    uint32_t first, count;       // vertices, three to a triangle
    uint32_t flags;              // XS_*
    float ax, ay, az;            // where Lua saw the anchor; points are round it when XS_ANCHOR
};
#pragma pack(pop)
static_assert(sizeof(XsVert) == 24 && sizeof(XsBatch) == 32, "layout");
constexpr uint32_t XS_DEPTH = 1, XS_ADD = 2, XS_ANCHOR = 4;
constexpr uint32_t XS_BEHIND = 8;   // drawn only where something is in front of it (depth GREATER): a faint pass
constexpr float kAnchorNear = 4.0f;   // a live place further than this from Lua's: some other model now; Lua's
constexpr int kMaxV = 16384, kMaxB = 64;
constexpr int kStale = 6;             // scene draws without a new hand-over: drawn no more (Lua stopped)

XsVert g_v[kMaxV];
XsBatch g_b[kMaxB];
int g_nv = 0, g_nb = 0;
volatile LONG g_age = kStale;

xs::ScreenV g_out[kMaxV * 2];

// ---------------------------------------------------------------- what the log gets

#pragma pack(push, 4)
struct XsStats {
    int32_t hook;
    uint32_t calls, drawn, faults, skipped, tris, lastHr;
    float costAvgMs, costMaxMs;
    uint32_t zenable, depthBound, depthFormat, vpW, vpH;
    uint32_t probed;             // how many times the depth state was read (0: not yet)
};
#pragma pack(pop)
XsStats g_st = {};
LARGE_INTEGER g_freq;
double g_costSum = 0, g_costMax = 0;
uint32_t g_costN = 0;
bool g_first = true;

bool readable(const void* p, size_t n) {
    MEMORY_BASIC_INFORMATION mbi;
    if (!VirtualQuery(p, &mbi, sizeof(mbi)) || mbi.State != MEM_COMMIT) return false;
    if (mbi.Protect & (PAGE_NOACCESS | PAGE_GUARD)) return false;
    return (const char*)p + n <= (const char*)mbi.BaseAddress + mbi.RegionSize;
}

// ---------------------------------------------------------------- the hook

unsigned char* findSite(int& found, Data*& data, bool& foreign) {
    found = 0; data = nullptr; foreign = false;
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
        auto* d = *(Data**)(hit + 2);
        if (readable(d, 16) && (memcmp(d->mark, kMark, 8) == 0 || memcmp(d->mark, kMarkTest, 8) == 0)) data = d;
        else foreign = true;
    }
    return hit;
}

void writeCode(unsigned char* code, unsigned char* site, Data* d) {
    unsigned char* t = code + kTramp;
    memcpy(t, site, kPro);
    t[kPro] = 0xE9;
    int32_t back = (int32_t)((site + kPro) - (t + kPro + 5));
    memcpy(t + kPro + 1, &back, 4);

    unsigned char* s = code + kStub;
    size_t k = 0;
    auto rel = [&](unsigned char* to) {
        int32_t r = (int32_t)(to - (s + k + 4));
        memcpy(s + k, &r, 4); k += 4;
    };
    s[k++] = 0x51;                                   // push ecx            (the renderer)
    s[k++] = 0xE8; rel(t);                           // call trampoline     (draw_scene as it was)
    s[k++] = 0x59;                                   // pop ecx
    s[k++] = 0x50;                                   // push eax            (its result, kept)
    s[k++] = 0x8B; s[k++] = 0x15;                    // mov edx, [&cb]
    { void* a = (void*)&d->cb; memcpy(s + k, &a, 4); k += 4; }
    s[k++] = 0x85; s[k++] = 0xD2;                    // test edx, edx
    s[k++] = 0x74; s[k++] = 0x06;                    // jz +6
    s[k++] = 0x51;                                   // push ecx
    s[k++] = 0xFF; s[k++] = 0xD2;                    // call edx
    s[k++] = 0x83; s[k++] = 0xC4; s[k++] = 0x04;     // add esp, 4
    s[k++] = 0x58;                                   // pop eax
    s[k++] = 0xC3;                                   // ret
}

int install() {
    if (g_data) return HOOK_ON;
    int found; Data* d; bool foreign;
    unsigned char* site = findSite(found, d, foreign);
    if (!site) {
        if (found == 0) snprintf(g_hookText, sizeof(g_hookText), "draw_scene not found (this game build differs)");
        else snprintf(g_hookText, sizeof(g_hookText), "draw_scene found %d times (left alone)", found);
        return HOOK_NOT_FOUND;
    }
    if (foreign) {
        snprintf(g_hookText, sizeof(g_hookText), "draw_scene already patched by something else (left alone)");
        return HOOK_FOREIGN;
    }
    if (d) {
        g_data = d; g_site = site;
        snprintf(g_hookText, sizeof(g_hookText), "draw_scene at %p, hooked earlier (reused)", site);
        return HOOK_ON;
    }
    d = (Data*)VirtualAlloc(nullptr, 4096, MEM_COMMIT | MEM_RESERVE, PAGE_READWRITE);
    auto* code = (unsigned char*)VirtualAlloc(nullptr, 4096, MEM_COMMIT | MEM_RESERVE, PAGE_READWRITE);
    if (!d || !code) {
        if (d) VirtualFree(d, 0, MEM_RELEASE);
        if (code) VirtualFree(code, 0, MEM_RELEASE);
        snprintf(g_hookText, sizeof(g_hookText), "VirtualAlloc failed");
        return HOOK_FAILED;
    }
    memset(code, 0xCC, 4096);
    d->cb = nullptr;
    memcpy(d->mark, kMark, 8);
    d->code = code;
    writeCode(code, site, d);
    DWORD old = 0;
    if (!VirtualProtect(code, 4096, PAGE_EXECUTE_READ, &old)) {
        VirtualFree(d, 0, MEM_RELEASE); VirtualFree(code, 0, MEM_RELEASE);
        snprintf(g_hookText, sizeof(g_hookText), "VirtualProtect (code) failed");
        return HOOK_FAILED;
    }
    FlushInstructionCache(GetCurrentProcess(), code, 4096);
    d->owner = code + kStub;
    MemoryBarrier();
    if (!VirtualProtect(site, kPro, PAGE_EXECUTE_READWRITE, &old)) {
        // (the two pages are left: nothing points at them)
        snprintf(g_hookText, sizeof(g_hookText), "VirtualProtect (draw_scene) failed");
        return HOOK_FAILED;
    }
    unsigned char patch[kPro] = { 0xFF, 0x25, 0, 0, 0, 0, 0x90, 0x90, 0x90 };
    void** slot = &d->owner;
    memcpy(patch + 2, &slot, 4);
    memcpy(site, patch, kPro);
    VirtualProtect(site, kPro, old, &old);
    FlushInstructionCache(GetCurrentProcess(), site, kPro);
    g_data = d; g_site = site;
    snprintf(g_hookText, sizeof(g_hookText), "draw_scene at %p hooked", site);
    return HOOK_ON;
}

// ---------------------------------------------------------------- drawing

constexpr DWORD kFvf = D3DFVF_XYZRHW | D3DFVF_DIFFUSE | D3DFVF_TEX1;
static_assert(sizeof(xs::ScreenV) == 28, "screen vertex");

struct Saved {
    DWORD rs[13]; DWORD ts0[10]; DWORD ts1; DWORD shader;
    IDirect3DBaseTexture8* tex;
};
const D3DRENDERSTATETYPE kRs[13] = { D3DRS_ALPHABLENDENABLE, D3DRS_SRCBLEND, D3DRS_DESTBLEND, D3DRS_ZENABLE,
    D3DRS_ZFUNC, D3DRS_ZWRITEENABLE, D3DRS_LIGHTING, D3DRS_CULLMODE, D3DRS_FOGENABLE, D3DRS_ALPHATESTENABLE,
    D3DRS_STENCILENABLE, D3DRS_COLORWRITEENABLE, D3DRS_SPECULARENABLE };
const D3DTEXTURESTAGESTATETYPE kTs[10] = { D3DTSS_COLOROP, D3DTSS_COLORARG1, D3DTSS_COLORARG2, D3DTSS_ALPHAOP,
    D3DTSS_ALPHAARG1, D3DTSS_ALPHAARG2, D3DTSS_ADDRESSU, D3DTSS_ADDRESSV, D3DTSS_MAGFILTER, D3DTSS_MINFILTER };

void save(IDirect3DDevice8* d, Saved& s) {
    for (int i = 0; i < 13; ++i) d->GetRenderState(kRs[i], &s.rs[i]);
    for (int i = 0; i < 10; ++i) d->GetTextureStageState(0, kTs[i], &s.ts0[i]);
    d->GetTextureStageState(1, D3DTSS_COLOROP, &s.ts1);
    d->GetVertexShader(&s.shader);
    s.tex = nullptr;
    d->GetTexture(0, &s.tex);
}

void restore(IDirect3DDevice8* d, Saved& s) {
    d->SetVertexShader(s.shader);
    d->SetTextureStageState(1, D3DTSS_COLOROP, s.ts1);
    for (int i = 9; i >= 0; --i) d->SetTextureStageState(0, kTs[i], s.ts0[i]);
    for (int i = 12; i >= 0; --i) d->SetRenderState(kRs[i], s.rs[i]);
    d->SetTexture(0, s.tex);
    if (s.tex) s.tex->Release();
}

void common(IDirect3DDevice8* d) {
    d->SetRenderState(D3DRS_ALPHABLENDENABLE, TRUE);
    d->SetRenderState(D3DRS_SRCBLEND, D3DBLEND_SRCALPHA);
    d->SetRenderState(D3DRS_ZFUNC, D3DCMP_LESSEQUAL);
    d->SetRenderState(D3DRS_ZWRITEENABLE, FALSE);
    d->SetRenderState(D3DRS_LIGHTING, FALSE);
    d->SetRenderState(D3DRS_CULLMODE, D3DCULL_NONE);
    d->SetRenderState(D3DRS_FOGENABLE, FALSE);
    d->SetRenderState(D3DRS_ALPHATESTENABLE, FALSE);
    d->SetRenderState(D3DRS_STENCILENABLE, FALSE);
    d->SetRenderState(D3DRS_COLORWRITEENABLE, 0xF);
    d->SetRenderState(D3DRS_SPECULARENABLE, FALSE);
    d->SetTextureStageState(0, D3DTSS_COLORARG1, D3DTA_TEXTURE);
    d->SetTextureStageState(0, D3DTSS_COLORARG2, D3DTA_DIFFUSE);
    d->SetTextureStageState(0, D3DTSS_ALPHAARG1, D3DTA_TEXTURE);
    d->SetTextureStageState(0, D3DTSS_ALPHAARG2, D3DTA_DIFFUSE);
    d->SetTextureStageState(0, D3DTSS_ADDRESSU, D3DTADDRESS_CLAMP);
    d->SetTextureStageState(0, D3DTSS_ADDRESSV, D3DTADDRESS_CLAMP);
    d->SetTextureStageState(0, D3DTSS_MAGFILTER, D3DTEXF_LINEAR);
    d->SetTextureStageState(0, D3DTSS_MINFILTER, D3DTEXF_LINEAR);
    d->SetTextureStageState(1, D3DTSS_COLOROP, D3DTOP_DISABLE);
    d->SetVertexShader(kFvf);
}

bool finite3(float a, float b, float c) {
    return std::isfinite(a) && std::isfinite(b) && std::isfinite(c)
        && std::fabs(a) < 10000 && std::fabs(b) < 10000 && std::fabs(c) < 10000;
}

// the batch's anchor now: its model's own place when it is still where Lua saw it, else Lua's
void anchorOf(const XsBatch& b, float& x, float& y, float& z) {
    x = b.ax; y = b.ay; z = b.az;
    if (!(b.flags & XS_ANCHOR) || !b.actor) return;
    float lx, ly, lz;
    __try {
        const float* p = (const float*)(uintptr_t)(b.actor + 0x34);
        lx = p[0]; ly = p[1]; lz = p[2];
    } __except (EXCEPTION_EXECUTE_HANDLER) { return; }   // gone: Lua's place (the render state never half set)
    if (!finite3(lx, ly, lz)) return;
    if (std::fabs(lx - x) > kAnchorNear || std::fabs(ly - y) > kAnchorNear || std::fabs(lz - z) > kAnchorNear) return;
    x = lx; y = ly; z = lz;
}

void drawAll() {
    IDirect3DDevice8* d = g_dev;
    D3DMATRIX view, proj;
    D3DVIEWPORT8 port;
    if (FAILED(d->GetTransform(D3DTS_VIEW, &view)) || FAILED(d->GetTransform(D3DTS_PROJECTION, &proj))
        || FAILED(d->GetViewport(&port))) { ++g_st.skipped; return; }
    xs::Mat vp = xs::mul(*(const xs::Mat*)&view, *(const xs::Mat*)&proj);

    // every anchor read first, before any state is set (a model gone: its read is caught in anchorOf)
    static float anc[kMaxB][3];
    for (int bi = 0; bi < g_nb; ++bi) {
        anc[bi][0] = anc[bi][1] = anc[bi][2] = 0;
        if (g_b[bi].flags & XS_ANCHOR) anchorOf(g_b[bi], anc[bi][0], anc[bi][1], anc[bi][2]);
    }
    Saved sv;
    save(d, sv);
    common(d);
    uint32_t tris = 0;
    for (int bi = 0; bi < g_nb; ++bi) {
        const XsBatch& b = g_b[bi];
        if (b.count < 3 || b.first + b.count > (uint32_t)g_nv) continue;
        float ax = anc[bi][0], ay = anc[bi][1], az = anc[bi][2];
        int n = 0;
        for (uint32_t i = b.first; i + 3 <= b.first + b.count; i += 3) {
            xs::ClipV in[3], cut[4];
            for (int k = 0; k < 3; ++k) {
                const XsVert& v = g_v[i + k];
                in[k] = xs::toClip(vp, ax + v.x, ay + v.y, az + v.z, v.c, v.u, v.v);
            }
            int m = xs::clipNear(in, cut);
            if (m < 3) continue;
            xs::ScreenV s[4];
            bool ok = true;
            for (int k = 0; k < m && ok; ++k)
                ok = xs::toScreen(cut[k], (float)port.X, (float)port.Y, (float)port.Width, (float)port.Height, s[k]);
            if (!ok) continue;
            for (int t = 1; t + 1 < m; ++t) {   // a fan: one triangle, or two from a cut corner
                g_out[n++] = s[0]; g_out[n++] = s[t]; g_out[n++] = s[t + 1];
            }
        }
        if (n == 0) continue;
        d->SetTexture(0, (IDirect3DBaseTexture8*)(uintptr_t)b.tex);
        DWORD op = b.tex ? D3DTOP_MODULATE : D3DTOP_SELECTARG2;
        d->SetTextureStageState(0, D3DTSS_COLOROP, op);
        d->SetTextureStageState(0, D3DTSS_ALPHAOP, op);
        d->SetRenderState(D3DRS_DESTBLEND, (b.flags & XS_ADD) ? D3DBLEND_ONE : D3DBLEND_INVSRCALPHA);
        d->SetRenderState(D3DRS_ZENABLE, (b.flags & (XS_DEPTH | XS_BEHIND)) ? D3DZB_TRUE : D3DZB_FALSE);
        d->SetRenderState(D3DRS_ZFUNC, (b.flags & XS_BEHIND) ? D3DCMP_GREATER : D3DCMP_LESSEQUAL);
        HRESULT hr = d->DrawPrimitiveUP(D3DPT_TRIANGLELIST, n / 3, g_out, sizeof(xs::ScreenV));
        g_st.lastHr = (uint32_t)hr;
        if (SUCCEEDED(hr)) tris += n / 3;
    }
    restore(d, sv);
    g_st.tris = tris;
    if (tris) ++g_st.drawn;
}

// The depth state in the scene pass now: whether a depth surface is bound, ZENABLE, the viewport. Read every
// kProbeEvery scene draws, drawing or not (a load screen, a zone change: it can come and go).
constexpr uint32_t kProbeEvery = 30;
void probeDepth() {
    IDirect3DDevice8* d = g_dev;
    DWORD z = 0;
    d->GetRenderState(D3DRS_ZENABLE, &z);
    IDirect3DSurface8* ds = nullptr;
    D3DSURFACE_DESC dd = {};
    uint32_t bound = 0;
    if (SUCCEEDED(d->GetDepthStencilSurface(&ds)) && ds) { ds->GetDesc(&dd); ds->Release(); bound = 1; }
    D3DVIEWPORT8 port = {};
    d->GetViewport(&port);
    g_st.zenable = z; g_st.depthBound = bound; g_st.depthFormat = (uint32_t)dd.Format;
    g_st.vpW = port.Width; g_st.vpH = port.Height;
    ++g_st.probed;
}

void probeGuarded() {
    __try { probeDepth(); }
    __except (EXCEPTION_EXECUTE_HANDLER) { ++g_st.faults; }
}

void drawGuarded() {
    __try { drawAll(); }
    __except (EXCEPTION_EXECUTE_HANDLER) {
        ++g_st.faults;
        g_nb = 0;
        if (g_data) g_data->cb = nullptr;   // off at the first fault: never a crash; XIHQ draws as before
        g_hook = HOOK_FAULTS;
        snprintf(g_hookText, sizeof(g_hookText), "off after a fault while drawing");
    }
}

void __cdecl scene(void*) {
    InterlockedIncrement(&g_inflight);
    ++g_st.calls;
    if (g_dev && (g_first || g_st.calls % kProbeEvery == 0)) { g_first = false; probeGuarded(); }
    LONG age = InterlockedIncrement(&g_age);
    if (age <= kStale && g_nb > 0 && g_dev) {
        LARGE_INTEGER t0, t1;
        QueryPerformanceCounter(&t0);
        drawGuarded();
        QueryPerformanceCounter(&t1);
        double ms = (t1.QuadPart - t0.QuadPart) * 1000.0 / g_freq.QuadPart;
        g_costSum += ms; ++g_costN;
        if (ms > g_costMax) g_costMax = ms;
    }
    InterlockedDecrement(&g_inflight);
}

}   // namespace

extern "C" {

// 1: hooked, drawing what is handed over; 0 or less: not (xs_status says why)
__declspec(dllexport) int __cdecl xs_start(void* device) {
    QueryPerformanceFrequency(&g_freq);
    if (!device) { snprintf(g_hookText, sizeof(g_hookText), "no device"); g_hook = HOOK_FAILED; return HOOK_FAILED; }
    if (g_hook == HOOK_FAULTS) return HOOK_FAULTS;   // not again in this load
    g_dev = (IDirect3DDevice8*)device;
    int r = install();
    g_hook = r;
    if (r == HOOK_ON) { g_first = true; g_nb = 0; g_age = kStale; g_data->cb = &scene; }
    return r;
}

__declspec(dllexport) void __cdecl xs_stop() {
    if (g_data) g_data->cb = nullptr;
    for (int i = 0; i < 1000 && InterlockedCompareExchange(&g_inflight, 0, 0) != 0; ++i) Sleep(1);
    g_nb = 0;
    if (g_hook == HOOK_ON) g_hook = HOOK_NONE;
}

// This frame's triangles (drawn in the next scene pass, and the few after, until the next hand-over). 0 batches:
// nothing. Returns how many batches were taken.
__declspec(dllexport) int __cdecl xs_submit(const XsBatch* b, int nb, const XsVert* v, int nv) {
    if (nb < 0 || nv < 0) nb = nv = 0;
    if (nv > kMaxV) nv = kMaxV;
    if (nb > kMaxB) nb = kMaxB;
    if (nv) memcpy(g_v, v, sizeof(XsVert) * nv);
    if (nb) memcpy(g_b, b, sizeof(XsBatch) * nb);
    g_nv = nv; g_nb = nb;
    g_age = 0;
    return nb;
}

// the counts; the cost since the last call (avg and max)
__declspec(dllexport) void __cdecl xs_stats(XsStats* out) {
    g_st.hook = g_hook;
    g_st.costAvgMs = g_costN ? (float)(g_costSum / g_costN) : 0.0f;
    g_st.costMaxMs = (float)g_costMax;
    *out = g_st;
    g_costSum = 0; g_costMax = 0; g_costN = 0;
}

__declspec(dllexport) int __cdecl xs_status(char* buf, int len) {
    return snprintf(buf, len, "%s", g_hookText);
}

}   // extern "C"

BOOL WINAPI DllMain(HINSTANCE, DWORD reason, LPVOID) {
    if (reason == DLL_PROCESS_DETACH && g_data) g_data->cb = nullptr;   // the stub stays, calling nothing
    return TRUE;
}
