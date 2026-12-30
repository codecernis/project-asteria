//! Many small filled boxes drawn as one picture. Their edges fall where they fall between pixels.

use crate::word::Picture;

/// Points from the top left, and 0xRRGGBB.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Bar {
    pub x: f64,
    pub y: f64,
    pub width: f64,
    pub height: f64,
    pub ink: u32,
}

/// `width` and `height` are the picture's, in points.
pub fn draw(bars: impl Iterator<Item = Bar>, width: f64, height: f64, density: f64) -> Picture {
    let (wide, tall) = ((width * density).ceil().max(1.0) as usize, (height * density).ceil().max(1.0) as usize);
    let mut pixels = vec![0u8; wide * tall * 4];
    for bar in bars {
        let (left, right) = ((bar.x * density).max(0.0), ((bar.x + bar.width) * density).min(wide as f64));
        let (top, bottom) = ((bar.y * density).max(0.0), ((bar.y + bar.height) * density).min(tall as f64));
        for y in top as usize..bottom.ceil().max(0.0) as usize {
            let down = (bottom.min(y as f64 + 1.0) - top.max(y as f64)) * 255.0;
            for x in left as usize..right.ceil().max(0.0) as usize {
                let cover = (down * (right.min(x as f64 + 1.0) - left.max(x as f64))).round() as u32;
                let to = &mut pixels[(y * wide + x) * 4..][..4];
                for (k, part) in [bar.ink >> 16 & 0xFF, bar.ink >> 8 & 0xFF, bar.ink & 0xFF, 255].into_iter().enumerate() {
                    to[k] = ((part * cover + u32::from(to[k]) * (255 - cover) + 127) / 255) as u8;
                }
            }
        }
    }
    Picture { pixels, width: wide as u32, height: tall as u32, left: 0, top: 0 }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_bar_covers_what_it_covers() {
        let bar = |x, width| Bar { x, y: 0.0, width, height: 1.0, ink: 0xFF8000 };
        let p = draw([bar(0.5, 1.5), bar(-5.0, 2.0), bar(9.0, 9.0)].into_iter(), 4.0, 1.0, 1.0);
        assert_eq!((p.width, p.height), (4, 1));
        assert_eq!(&p.pixels, &[128, 64, 0, 128, 255, 128, 0, 255, 0, 0, 0, 0, 0, 0, 0, 0]);
    }
}
