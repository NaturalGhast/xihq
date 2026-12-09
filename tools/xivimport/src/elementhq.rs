//! XIHQ's element icons in the XIV look: Eureka's painted element art (ui/uld/EurekaElementalEdit_hr1.tex, the
//! six panels of its part list 3), each cut tight round its picture and made small here, once, with a good
//! filter (Lanczos 3), a light sharpen and a lift in brightness. Drawn as is, a 176-pixel panel at 16 pixels is
//! sampled about 11:1 by the GPU (XIHQ's textures have no mip levels) and comes out grainy and dim.
//!
//! Written as one texture, tex\ElementsHQ.png: a row per size (SIZES), Fire, Ice, Wind, Earth, Lightning, Water
//! across. The interface "ElementsHQ" in parts.lua has a part list per size (by the size), the six in that order,
//! in half pixels as the interfaces' parts are. XIHQ draws the smallest size at least as big as the icon
//! (modules/ui/elements).

use std::fmt::Write as _;
use std::path::Path;

use physis::resource::ResourceResolver;
use physis::tex::Texture;

/// The sizes made (pixels across). Even, so the half-pixel parts are whole numbers.
pub const SIZES: &[u32] = &[12, 14, 16, 18, 20, 22, 24, 26, 28, 32, 36, 40, 48, 56, 64];
const SOURCE: &str = "ui/uld/EurekaElementalEdit_hr1.tex";
const PANEL: u32 = 176;
/// Each element's panel (top left, in the high-resolution texture): Fire, Ice, Wind, Earth, Lightning, Water.
/// The .uld's part list 3 (in half pixels): 1 Lightning, 2 Fire, 3 Earth, 4 Ice, 5 Water, 6 Wind.
const PANELS: [(u32, u32); 6] = [(176, 0), (176, 176), (176, 352), (0, 176), (0, 0), (0, 352)];
const SOLID: f32 = 90.0 / 255.0;   // the picture, for the tight cut (its glow is fainter)
const MARGIN: u32 = 4;             // pixels of glow kept round it
const SHARPEN: f32 = 1.2;          // unsharp mask amount, at the small size
const LIFT: f32 = 1.35;            // brightness

/// RGBA, 0..1, alpha premultiplied.
struct Img { w: usize, h: usize, px: Vec<[f32; 4]> }

fn lanczos(x: f32) -> f32 {
    let x = x.abs();
    if x < 1e-6 { return 1.0; }
    if x >= 3.0 { return 0.0; }
    let p = std::f32::consts::PI * x;
    3.0 * p.sin() * (p / 3.0).sin() / (p * p)
}

/// One direction of a Lanczos 3 resample (horizontal when `across`).
fn pass(src: &Img, n: usize, across: bool) -> Img {
    let (sn, other) = if across { (src.w, src.h) } else { (src.h, src.w) };
    let scale = sn as f32 / n as f32;
    let wide = scale.max(1.0);
    let support = 3.0 * wide;
    let (w, h) = if across { (n, src.h) } else { (src.w, n) };
    let mut out = Img { w, h, px: vec![[0.0; 4]; w * h] };
    for i in 0..n {
        let centre = (i as f32 + 0.5) * scale - 0.5;
        let lo = (centre - support).floor().max(0.0) as usize;
        let hi = ((centre + support).ceil() as usize).min(sn - 1);
        let mut ws = Vec::with_capacity(hi - lo + 1);
        let mut total = 0.0;
        for s in lo..=hi {
            let wgt = lanczos((s as f32 - centre) / wide);
            ws.push(wgt);
            total += wgt;
        }
        for o in 0..other {
            let mut acc = [0.0f32; 4];
            for (k, s) in (lo..=hi).enumerate() {
                let p = if across { src.px[o * src.w + s] } else { src.px[s * src.w + o] };
                for c in 0..4 { acc[c] += p[c] * ws[k]; }
            }
            let at = if across { o * w + i } else { i * w + o };
            out.px[at] = acc.map(|v| v / total);
        }
    }
    out
}

fn resize(src: &Img, n: usize) -> Img { pass(&pass(src, n, true), n, false) }

/// Unsharp mask: a 3 x 3 blur (1 2 1) taken away, by `amount`; then made valid again (colour within alpha).
fn sharpen(img: &mut Img, amount: f32) {
    let (w, h) = (img.w as isize, img.h as isize);
    let at = |x: isize, y: isize| -> [f32; 4] { img.px[(y.clamp(0, h - 1) * w + x.clamp(0, w - 1)) as usize] };
    let mut out = img.px.clone();
    for y in 0..h {
        for x in 0..w {
            let mut blur = [0.0f32; 4];
            for dy in -1..=1isize {
                for dx in -1..=1isize {
                    let k = [1.0, 2.0, 1.0][(dx + 1) as usize] * [1.0, 2.0, 1.0][(dy + 1) as usize] / 16.0;
                    let p = at(x + dx, y + dy);
                    for c in 0..4 { blur[c] += p[c] * k; }
                }
            }
            let p = at(x, y);
            let mut v = [0.0f32; 4];
            for c in 0..4 { v[c] = p[c] + amount * (p[c] - blur[c]); }
            let a = v[3].clamp(0.0, 1.0);
            out[(y * w + x) as usize] = [v[0].clamp(0.0, a), v[1].clamp(0.0, a), v[2].clamp(0.0, a), a];
        }
    }
    img.px = out;
}

/// The square to cut from a panel: round its solid picture, MARGIN more, kept inside the panel.
fn tight(src: &Img, px: u32, py: u32) -> (u32, u32, u32) {
    let (mut x0, mut y0, mut x1, mut y1) = (PANEL, PANEL, 0, 0);
    for y in 0..PANEL {
        for x in 0..PANEL {
            if src.px[((py + y) as usize) * src.w + (px + x) as usize][3] > SOLID {
                x0 = x0.min(x); y0 = y0.min(y); x1 = x1.max(x + 1); y1 = y1.max(y + 1);
            }
        }
    }
    if x1 <= x0 || y1 <= y0 { return (px, py, PANEL); }
    let side = ((x1 - x0).max(y1 - y0) + 2 * MARGIN).min(PANEL);
    let cx = (x0 + x1) / 2;
    let cy = (y0 + y1) / 2;
    let left = cx.saturating_sub(side / 2).min(PANEL - side);
    let top = cy.saturating_sub(side / 2).min(PANEL - side);
    (px + left, py + top, side)
}

fn cut(src: &Img, x: u32, y: u32, side: u32) -> Img {
    let n = side as usize;
    let mut px = Vec::with_capacity(n * n);
    for j in 0..n {
        let row = (y as usize + j) * src.w + x as usize;
        px.extend_from_slice(&src.px[row..row + n]);
    }
    Img { w: n, h: n, px }
}

/// Makes tex\ElementsHQ.png and returns its entry for parts.lua (and its sizes for textures.lua), or None when
/// the client hasn't the art.
pub fn export(res: &mut ResourceResolver, out: &Path) -> Option<(String, (u32, u32, u32, u32))> {
    let tex: Texture = res.parsed::<Texture>(SOURCE).ok()?;
    let rgba = tex.decode(0, 0)?;
    let (w, h) = (rgba.width as usize, rgba.height as usize);
    if w < 2 * PANEL as usize || h < 3 * PANEL as usize { return None; }
    let px = rgba.data.chunks_exact(4).map(|p| {
        let a = p[3] as f32 / 255.0;
        [p[0] as f32 / 255.0 * a, p[1] as f32 / 255.0 * a, p[2] as f32 / 255.0 * a, a]
    }).collect();
    let src = Img { w, h, px };
    let cuts: Vec<Img> = PANELS.iter().map(|&(x, y)| { let (cx, cy, s) = tight(&src, x, y); cut(&src, cx, cy, s) }).collect();

    let aw = 6 * *SIZES.iter().max()? ;
    let ah: u32 = SIZES.iter().sum();
    let (pw, ph) = (aw.next_power_of_two(), ah.next_power_of_two());
    let mut atlas = vec![0u8; (pw * ph * 4) as usize];
    let mut lua = String::from("  [\"ElementsHQ\"] = {\n    assets = {\n      [1] = \"ElementsHQ\",\n    },\n    parts = {\n");
    let mut top = 0u32;
    for &n in SIZES {
        let _ = write!(lua, "      [{n}] = {{");
        for (e, c) in cuts.iter().enumerate() {
            let mut small = resize(c, n as usize);
            sharpen(&mut small, SHARPEN);
            let left = e as u32 * n;
            for j in 0..n as usize {
                for i in 0..n as usize {
                    let p = small.px[j * n as usize + i];
                    let a = p[3];
                    let rgb = if a > 1e-4 { [p[0] / a, p[1] / a, p[2] / a].map(|v| (v * LIFT).clamp(0.0, 1.0)) } else { [0.0; 3] };
                    let o = (((top as usize + j) * pw as usize) + left as usize + i) * 4;
                    atlas[o] = (rgb[0] * 255.0).round() as u8;
                    atlas[o + 1] = (rgb[1] * 255.0).round() as u8;
                    atlas[o + 2] = (rgb[2] * 255.0).round() as u8;
                    atlas[o + 3] = (a * 255.0).round() as u8;
                }
            }
            let _ = write!(lua, " {{ 1, {}, {}, {}, {} }},", left / 2, top / 2, n / 2, n / 2);
        }
        lua.push_str(" },\n");
        top += n;
    }
    lua.push_str("    },\n  },\n");
    crate::write_png(&out.join("tex").join("ElementsHQ.png"), pw, ph, &atlas).ok()?;
    Some((lua, (aw, ah, pw, ph)))
}
