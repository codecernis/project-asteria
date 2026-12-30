//! The only calls to macOS in this crate.

use std::path::{Path, PathBuf};

/// A font file, which of the fonts in it, by its PostScript name, and its weight if that can vary.
pub struct FontFile {
    pub path: PathBuf,
    pub name: String,
    pub weight: Option<f32>,
}

/// The font macOS itself would draw a letter in when the font at `main` lacks it.
#[cfg(target_os = "macos")]
pub fn stand_in(main: &Path, weight: f32, c: char) -> Option<FontFile> {
    use objc2_core_foundation::{CFDictionary, CFNumber, CFRange, CFRetained, CFString, CFType, CFURL};
    use objc2_core_text::{CTFont, CTFontDescriptor, CTFontManagerCreateFontDescriptorsFromURL, kCTFontURLAttribute};

    // Four letters read as one number, which is how macOS names a font's axes.
    const WEIGHT: i64 = 0x7767_6874;
    // SAFETY: each call gets live objects of the types it asks for, and what comes back is checked before use.
    unsafe {
        let url = CFURL::from_file_path(main)?;
        let found = CTFontManagerCreateFontDescriptorsFromURL(&url)?.cast_unchecked::<CTFontDescriptor>().get(0)?;
        let varied = found.copy_with_variation(&CFNumber::new_i64(WEIGHT), f64::from(weight));
        let font = CTFont::with_font_descriptor(&varied, 74.0, std::ptr::null());
        let text = CFString::from_str(c.encode_utf8(&mut [0; 4]));
        let other = font.for_string(&text, CFRange { location: 0, length: c.len_utf16() as isize });
        let path = other.attribute(kCTFontURLAttribute)?.downcast::<CFURL>().ok()?.to_file_path()?;
        let weight = other.variation().and_then(|axes: CFRetained<CFDictionary>| {
            let axes = axes.cast_unchecked::<CFNumber, CFType>();
            let value = axes.get(&CFNumber::new_i64(WEIGHT))?.downcast::<CFNumber>().ok()?;
            Some(value.as_f64()? as f32)
        });
        Some(FontFile { path, name: other.post_script_name().to_string(), weight })
    }
}

#[cfg(not(target_os = "macos"))]
pub fn stand_in(_: &Path, _: f32, _: char) -> Option<FontFile> {
    None
}
