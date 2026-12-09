//! An interface's animations (a .uld's "tlhd" block): what the hand cursor's poke and such are made of. Written
//! into parts.lua for the interfaces in ANIMATED only, beside their parts:
//!
//! ```lua
//! timelines = {
//!   [2] = {
//!     anims = { { 1, 20, position = { { 1, 1, -4, 0 }, { 2, 1, 0, 0 } }, rotation = { { 1, 1, 0 } } } },
//!     labels = { { 1, 40, { { 1, 101, 0, 0 }, { 20, 0, 2, 101 } } } },
//!   },
//! },
//! ```
//!
//! anims: { first frame, last frame, <what> = { { frame, interpolation, value... } } }, at 30 frames a second.
//! labels: { first frame, last frame, { { frame, label, command, jump to } } } (command 2: jump to that label).
//! <what>: position (x, y), rotation (radians), scale (x, y), alpha (0-255), color (add r g b, multiply r g b),
//! textcolor, edgecolor (r g b a), part (index in the part list), number.

/// The interfaces whose animations are written.
pub const ANIMATED: &[&str] = &["Cursor", "CursorRect", "CursorLocation", "MainCross"];

const USAGE: &[&str] = &["position", "rotation", "scale", "alpha", "color", "textcolor", "edgecolor", "part", "number"];

fn u16_at(b: &[u8], o: usize) -> Option<u16> { b.get(o..o + 2).map(|s| u16::from_le_bytes([s[0], s[1]])) }
fn u32_at(b: &[u8], o: usize) -> Option<u32> { b.get(o..o + 4).map(|s| u32::from_le_bytes([s[0], s[1], s[2], s[3]])) }
fn f32_at(b: &[u8], o: usize) -> Option<f32> { u32_at(b, o).map(f32::from_bits) }

/// A number as Lua writes it: whole numbers plainly, the rest to 6 places, trailing zeros dropped.
fn num(v: f64) -> String {
    if v.fract() == 0.0 && v.abs() < 1e9 { return format!("{}", v as i64); }
    let s = format!("{v:.6}");
    s.trim_end_matches('0').trim_end_matches('.').to_string()
}

/// A keyframe's values (they start at v, n bytes) by the group's type.
fn values(b: &[u8], v: usize, n: usize, kind: u16) -> Option<Vec<f64>> {
    let mut out = Vec::new();
    match kind {
        0..=2 => for i in 0..(kind as usize + 1) { out.push(f32_at(b, v + i * 4)? as f64); },
        3..=5 => for i in 0..(kind as usize - 2) { out.push(*b.get(v + i)? as i8 as f64); },
        6..=8 | 24 => for i in 0..(if kind == 24 { 4 } else { kind as usize - 5 }) { out.push(*b.get(v + i)? as f64); },
        9..=11 => for i in 0..(kind as usize - 8) { out.push(u16_at(b, v + i * 2)? as i16 as f64); },
        12..=14 => for i in 0..(kind as usize - 11) { out.push(u16_at(b, v + i * 2)? as f64); },
        15..=17 => for i in 0..(kind as usize - 14) { out.push(u32_at(b, v + i * 4)? as i32 as f64); },
        18..=20 => for i in 0..(kind as usize - 17) { out.push(u32_at(b, v + i * 4)? as f64); },
        25 => {   // a node's tint: add r g b (i16), multiply r g b (u8)
            for i in 0..3 { out.push(u16_at(b, v + i * 2)? as i16 as f64); }
            for i in 0..3 { out.push(*b.get(v + 6 + i)? as f64); }
        }
        _ => return None,
    }
    if out.is_empty() || n == 0 { return None; }
    Some(out)
}

/// One frame-data block's key groups ({ first, last, groups }) as Lua, the labels' form when labels is set.
fn frames(b: &[u8], o: usize, labels: bool) -> Option<(String, usize)> {
    let (from, to, size, groups) = (u32_at(b, o)?, u32_at(b, o + 4)?, u32_at(b, o + 8)? as usize, u32_at(b, o + 12)?);
    let mut s = format!("{{ {from}, {to}");
    if labels { s.push_str(", {"); }
    let mut g = o + 16;
    for _ in 0..groups.min(64) {
        let (usage, kind, gsize, count) = (u16_at(b, g)?, u16_at(b, g + 2)?, u16_at(b, g + 4)? as usize, u16_at(b, g + 6)?);
        let mut keys = String::new();
        let mut k = g + 8;
        for _ in 0..count.min(512) {
            let (frame, ksize, interp) = (u32_at(b, k)?, u16_at(b, k + 4)? as usize, *b.get(k + 6)?);
            if ksize < 16 { break; }
            if labels {
                if kind == 25 || kind == 26 {
                    let (label, cmd, jump) = (u16_at(b, k + 16)?, *b.get(k + 18)?, *b.get(k + 19)?);
                    keys.push_str(&format!(" {{ {frame}, {label}, {cmd}, {jump} }},"));
                }
            } else if let Some(v) = values(b, k + 16, ksize - 16, kind) {
                let vs: Vec<String> = v.iter().map(|x| num(*x)).collect();
                keys.push_str(&format!(" {{ {frame}, {interp}, {} }},", vs.join(", ")));
            }
            k += ksize;
        }
        if labels { s.push_str(&keys); }
        else if let Some(name) = USAGE.get(usage as usize) {
            if !keys.is_empty() { s.push_str(&format!(", {name} = {{{keys} }}")); }
        }
        if gsize < 8 { break; }
        g += gsize;
    }
    if labels { s.push_str(" }"); }
    s.push_str(" }");
    Some((s, size))
}

/// The "timelines = { ... }," lines for parts.lua (indented for an interface's entry); empty when it has none.
pub fn lua(b: &[u8]) -> String {
    let Some(at) = b.windows(4).position(|w| w == b"tlhd") else { return String::new() };
    let Some(count) = u32_at(b, at + 8) else { return String::new() };
    let mut out = String::from("    timelines = {\n");
    let mut o = at + 16;
    let mut any = false;
    for _ in 0..count.min(1024) {
        let (Some(id), Some(size), Some(na), Some(nl)) = (u32_at(b, o), u32_at(b, o + 4), u16_at(b, o + 8), u16_at(b, o + 10)) else { break };
        if size < 12 { break; }
        let mut p = o + 12;
        let mut anims = Vec::new();
        let mut labels = Vec::new();
        for i in 0..(na as usize + nl as usize).min(256) {
            let Some((s, fsize)) = frames(b, p, i >= na as usize) else { break };
            if i < na as usize { anims.push(s); } else { labels.push(s); }
            if fsize < 16 { break; }
            p += fsize;
        }
        out.push_str(&format!("      [{id}] = {{ anims = {{ {} }}, labels = {{ {} }} }},\n", anims.join(", "), labels.join(", ")));
        any = true;
        o += size as usize;
    }
    out.push_str("    },\n");
    if any { out } else { String::new() }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn le32(v: &mut Vec<u8>, x: u32) { v.extend_from_slice(&x.to_le_bytes()); }
    fn le16(v: &mut Vec<u8>, x: u16) { v.extend_from_slice(&x.to_le_bytes()); }
    fn key(v: &mut Vec<u8>, frame: u32, size: u16, interp: u8) {
        le32(v, frame); le16(v, size); v.push(interp); v.push(0); le32(v, 0); le32(v, 1f32.to_bits());
    }

    /// The hand cursor's: a label set looping 1-20, and an animation poking it 4 left and back.
    fn hand() -> Vec<u8> {
        let mut labels = Vec::new();
        key(&mut labels, 1, 20, 0); le16(&mut labels, 101); labels.push(0); labels.push(0);
        key(&mut labels, 20, 20, 0); le16(&mut labels, 0); labels.push(2); labels.push(101);
        let mut lgroup = Vec::new();
        le16(&mut lgroup, 0); le16(&mut lgroup, 25); le16(&mut lgroup, 8 + labels.len() as u16); le16(&mut lgroup, 2);
        lgroup.extend(labels);
        let mut keys = Vec::new();
        key(&mut keys, 1, 24, 1); le32(&mut keys, (-4f32).to_bits()); le32(&mut keys, 0);
        key(&mut keys, 2, 24, 1); le32(&mut keys, 0); le32(&mut keys, 0);
        let mut agroup = Vec::new();
        le16(&mut agroup, 0); le16(&mut agroup, 1); le16(&mut agroup, 8 + keys.len() as u16); le16(&mut agroup, 2);
        agroup.extend(keys);
        let block = |g: &Vec<u8>| { let mut f = Vec::new(); le32(&mut f, 1); le32(&mut f, 20); le32(&mut f, 16 + g.len() as u32); le32(&mut f, 1); f.extend(g); f };
        let (lb, ab) = (block(&lgroup), block(&agroup));
        let mut b = b"junk".to_vec();
        b.extend_from_slice(b"tlhd0100"); le32(&mut b, 2); le32(&mut b, 0);
        le32(&mut b, 1); le32(&mut b, 12 + lb.len() as u32); le16(&mut b, 0); le16(&mut b, 1); b.extend(lb);
        le32(&mut b, 2); le32(&mut b, 12 + ab.len() as u32); le16(&mut b, 1); le16(&mut b, 0); b.extend(ab);
        b
    }

    #[test]
    fn reads_the_hand() {
        let s = lua(&hand());
        assert!(s.contains("[1] = { anims = {  }, labels = { { 1, 20, { { 1, 101, 0, 0 }, { 20, 0, 2, 101 }, } } } }"), "{s}");
        assert!(s.contains("[2] = { anims = { { 1, 20, position = { { 1, 1, -4, 0 }, { 2, 1, 0, 0 }, } } }, labels = {  } }"), "{s}");
    }

    #[test]
    fn nothing_without_a_timeline() {
        assert_eq!(lua(b"uldh0100 no timelines here"), "");
        assert_eq!(num(0.7853982), "0.785398");
        assert_eq!(num(-4.0), "-4");
    }
}
