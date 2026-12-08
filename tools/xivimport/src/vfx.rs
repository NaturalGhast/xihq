//! The target markers' art: the ground ring under a target (the effect vfx/common/eff/ui_tgl001a_o.avfx and its
//! glow layer 001b) is drawn from these effect textures. XIHQ draws its ring from them, and its own drawn ring
//! when they aren't imported. Written to xiv\tex\vfx\<name>.png, not themed, not in textures.lua.

use physis::resource::ResourceResolver;
use physis::tex::Texture;
use std::fs;
use std::path::Path;

/// The ring band (lines, glow), the front arrowhead (lines, glow), the flank arcs and the chevrons.
/// (uitgl03_o and uitgl04_o are A8_UNORM, which physis can't decode; nothing draws them.)
pub const TEXTURES: &[&str] = &[
    "uitgl01_o", "uitgl02_o", "uitgl05_o", "uitgl06_o", "uitgl08_o", "uitgl09_o", "uitgl10_o", "uitgl11_o",
];

/// Makes the pixels white with their light in alpha: alpha * max(r, g, b) / 255. Some of these are light on
/// black (alpha 255), some alpha masks on white: both come out the same kind, tinted by the drawing colour.
pub fn whiten(rgba: &mut [u8]) {
    for px in rgba.chunks_exact_mut(4) {
        let m = px[0].max(px[1]).max(px[2]) as u32;
        px[3] = ((px[3] as u32 * m + 127) / 255) as u8;
        px[0] = 255;
        px[1] = 255;
        px[2] = 255;
    }
}

/// Puts a picture on a power-of-two canvas (Direct3D 8 would stretch it otherwise), top-left aligned.
fn pad(rgba: &[u8], w: u32, h: u32) -> (Vec<u8>, u32, u32) {
    let (pw, ph) = (w.next_power_of_two(), h.next_power_of_two());
    if (pw, ph) == (w, h) { return (rgba.to_vec(), w, h); }
    let mut canvas = vec![0u8; (pw * ph * 4) as usize];
    for y in 0..h as usize {
        let row = w as usize * 4;
        canvas[y * pw as usize * 4..y * pw as usize * 4 + row].copy_from_slice(&rgba[y * row..(y + 1) * row]);
    }
    (canvas, pw, ph)
}

/// Writes the ones this client has; returns how many.
pub fn export(res: &mut ResourceResolver, out: &Path) -> usize {
    let dir = out.join("tex").join("vfx");
    if fs::create_dir_all(&dir).is_err() { return 0; }
    let mut n = 0;
    for name in TEXTURES {
        let Some(img) = res.parsed::<Texture>(&format!("vfx/common/texture/{name}.atex")).ok().and_then(|t| t.decode(0, 0)) else { continue };
        let (w, h) = (img.width as u32, img.height as u32);
        if (w * h * 4) as usize != img.data.len() { continue; }
        let mut rgba = img.data;
        whiten(&mut rgba);
        let (rgba, pw, ph) = pad(&rgba, w, h);
        if crate::write_png(&dir.join(format!("{name}.png")), pw, ph, &rgba).is_ok() { n += 1; }
    }
    n
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn light_on_black_and_alpha_masks_come_out_alike() {
        // light on black, opaque: its brightness becomes alpha
        let mut a = vec![200, 100, 50, 255, 0, 0, 0, 255];
        whiten(&mut a);
        assert_eq!(a, vec![255, 255, 255, 200, 255, 255, 255, 0]);
        // an alpha mask on white: alpha kept
        let mut b = vec![255, 255, 255, 128];
        whiten(&mut b);
        assert_eq!(b, vec![255, 255, 255, 128]);
        // both at once: the two multiply
        let mut c = vec![128, 0, 0, 128];
        whiten(&mut c);
        assert_eq!(c[3], 64);
    }

    #[test]
    fn padded_to_powers_of_two_only_when_needed() {
        let px = vec![9u8; 2 * 2 * 4];
        let (same, w, h) = pad(&px, 2, 2);
        assert_eq!((w, h), (2, 2));
        assert_eq!(same, px);
        let odd = vec![7u8; 3 * 2 * 4];
        let (p, w, h) = pad(&odd, 3, 2);
        assert_eq!((w, h), (4, 2));
        assert_eq!(&p[0..12], &odd[0..12]);
        assert_eq!(&p[12..16], &[0, 0, 0, 0]);
    }
}
