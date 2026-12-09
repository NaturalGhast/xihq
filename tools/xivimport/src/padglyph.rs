//! The controller's button pictures: XIV's own, from its font icon sheets (common/font/fonticon_xinput.tex
//! and fonticon_ps5.tex, mapped by common/font/gfdata.gfd). XIHQ draws its button badges with them (LB / RB on
//! tab rows, the face buttons in prompts, the cross hotbar's set badge), and its drawn badges when they aren't
//! imported. Each written to xiv\tex\pad\<family>\<name>.png at the sheet's high resolution, trimmed to what
//! shows, with
//! xiv\tex\pad\glyphs.lua giving each one's size: { xbox = { a = { w, h, canvas w, canvas h }, ... }, ps = ... }.

use physis::resource::ResourceResolver;
use physis::tex::Texture;
use std::fs;
use std::path::Path;

/// XIV's glyph ids (gfdata.gfd) and XIHQ's names for them. a b x y are the face buttons by place (a south,
/// b east, x west, y north), as XIHQ names them whatever the pad.
pub const GLYPHS: &[(u16, &str)] = &[
    (1, "up"), (2, "down"), (3, "left"), (4, "right"), (5, "dpad_ud"), (6, "dpad_lr"), (7, "dpad"),
    (8, "b"), (9, "a"), (10, "x"), (11, "y"),
    (12, "l1"), (13, "r1"), (14, "l2"), (15, "r2"), (16, "l3"), (17, "r3"),
    (18, "start"), (19, "select"),
    (20, "ls"), (21, "ls_ud"), (22, "ls_lr"), (23, "rs"), (24, "rs_ud"), (25, "rs_lr"),
];

/// The sheets: XIV's file and XIHQ's family.
pub const SHEETS: &[(&str, &str)] = &[("fonticon_xinput", "xbox"), ("fonticon_ps5", "ps")];

/// The high-resolution glyphs sit under the normal ones: at twice the rect, this far down.
const HR_TOP: u32 = 341;

/// gfdata.gfd: "gftd0100", a count, 8 bytes, then 16 bytes a glyph: id, x, y, w, h (u16), 6 more.
pub fn rects(gfd: &[u8]) -> Vec<(u16, u32, u32, u32, u32)> {
    let mut out = Vec::new();
    if gfd.len() < 16 || &gfd[..4] != b"gftd" { return out; }
    let n = u32::from_le_bytes([gfd[8], gfd[9], gfd[10], gfd[11]]) as usize;
    let u = |o: usize| u16::from_le_bytes([gfd[o], gfd[o + 1]]);
    for i in 0..n {
        let o = 16 + i * 16;
        if o + 16 > gfd.len() { break; }
        let (w, h) = (u(o + 6) as u32, u(o + 8) as u32);
        if w == 0 || h == 0 { continue; }
        out.push((u(o), u(o + 2) as u32, u(o + 4) as u32, w, h));
    }
    out
}

/// A rect cut from an RGBA picture sw wide, on a power-of-two canvas, top-left aligned.
pub fn cut(rgba: &[u8], sw: u32, x: u32, y: u32, w: u32, h: u32) -> (Vec<u8>, u32, u32) {
    let (pw, ph) = (w.next_power_of_two(), h.next_power_of_two());
    let mut canvas = vec![0u8; (pw * ph * 4) as usize];
    for row in 0..h {
        let src = (((y + row) * sw + x) * 4) as usize;
        let dst = (row * pw * 4) as usize;
        canvas[dst..dst + (w * 4) as usize].copy_from_slice(&rgba[src..src + (w * 4) as usize]);
    }
    (canvas, pw, ph)
}

/// The part of a rect that shows (alpha over a trace), a pixel kept round it: x, y, w, h (the rect if none).
pub fn ink(rgba: &[u8], sw: u32, x: u32, y: u32, w: u32, h: u32) -> (u32, u32, u32, u32) {
    let (mut x0, mut y0, mut x1, mut y1) = (u32::MAX, u32::MAX, 0, 0);
    for yy in y..y + h {
        for xx in x..x + w {
            if rgba[((yy * sw + xx) * 4 + 3) as usize] > 8 {
                x0 = x0.min(xx); y0 = y0.min(yy); x1 = x1.max(xx); y1 = y1.max(yy);
            }
        }
    }
    if x0 == u32::MAX { return (x, y, w, h); }
    let (x0, y0) = (x0.saturating_sub(1).max(x), y0.saturating_sub(1).max(y));
    let (x1, y1) = ((x1 + 1).min(x + w - 1), (y1 + 1).min(y + h - 1));
    (x0, y0, x1 - x0 + 1, y1 - y0 + 1)
}

/// Writes the glyphs this client has and glyphs.lua; returns how many.
pub fn export(res: &mut ResourceResolver, out: &Path) -> usize {
    let dir = out.join("tex").join("pad");
    let Ok(gfd) = res.read("common/font/gfdata.gfd") else { return 0 };
    let rects = rects(&gfd);
    let mut lua = String::from("-- XIV's controller glyphs (xihq-xivimport): name = { w, h, canvas w, canvas h }\nreturn {\n");
    let mut n = 0;
    for (file, family) in SHEETS {
        let Some(img) = res.parsed::<Texture>(&format!("common/font/{file}.tex")).ok().and_then(|t| t.decode(0, 0)) else { continue };
        let (sw, sh) = (img.width as u32, img.height as u32);
        if (sw * sh * 4) as usize != img.data.len() { continue; }
        let fdir = dir.join(family);
        if fs::create_dir_all(&fdir).is_err() { continue; }
        lua.push_str(&format!("  {family} = {{\n"));
        for (id, name) in GLYPHS {
            let Some(&(_, x, y, w, h)) = rects.iter().find(|r| r.0 == *id) else { continue };
            let (x, y, w, h) = (x * 2, y * 2 + HR_TOP, w * 2, h * 2);
            if x + w > sw || y + h > sh { continue; }
            let (x, y, w, h) = ink(&img.data, sw, x, y, w, h);
            let (rgba, pw, ph) = cut(&img.data, sw, x, y, w, h);
            if crate::write_png(&fdir.join(format!("{name}.png")), pw, ph, &rgba).is_ok() {
                lua.push_str(&format!("    {name} = {{ {w}, {h}, {pw}, {ph} }},\n"));
                n += 1;
            }
        }
        lua.push_str("  },\n");
    }
    lua.push_str("}\n");
    if n > 0 && fs::write(dir.join("glyphs.lua"), lua).is_err() { return 0; }
    n
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn reads_rects() {
        let mut b = b"gftd0100".to_vec();
        b.extend_from_slice(&2u32.to_le_bytes());
        b.extend_from_slice(&[0; 4]);
        for e in [[12u16, 20, 40, 20, 20, 0, 0, 0], [26, 0, 0, 0, 0, 0, 1, 0]] {
            for v in e { b.extend_from_slice(&v.to_le_bytes()); }
        }
        assert_eq!(rects(&b), vec![(12, 20, 40, 20, 20)]);   // (a redirect with no size skipped)
        assert!(rects(b"nope").is_empty());
    }

    #[test]
    fn cuts_onto_a_canvas() {
        let mut src = vec![0u8; 4 * 4 * 4];
        src[((1 * 4 + 2) * 4) as usize] = 9;   // pixel (2, 1)
        let (c, pw, ph) = cut(&src, 4, 2, 1, 2, 3);
        assert_eq!((pw, ph), (2, 4));
        assert_eq!(c[0], 9);
        assert_eq!(c.len(), 2 * 4 * 4);
    }

    #[test]
    fn trims_to_the_ink() {
        let mut src = vec![0u8; 8 * 8 * 4];
        src[((3 * 8 + 4) * 4 + 3) as usize] = 255;   // one pixel at (4, 3)
        assert_eq!(ink(&src, 8, 0, 0, 8, 8), (3, 2, 3, 3));
        assert_eq!(ink(&src, 8, 4, 3, 1, 1), (4, 3, 1, 1));   // (kept inside the rect)
        assert_eq!(ink(&vec![0u8; 8 * 8 * 4], 8, 1, 1, 2, 2), (1, 1, 2, 2));   // (empty: the rect)
    }
}
