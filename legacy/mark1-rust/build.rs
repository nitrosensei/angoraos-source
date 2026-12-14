//! Derleme betiği: bağlayıcı betiği ve açılış logosu.
//!
//! `assets/boot-logo.png` varsa RGBA'ya çevrilip kernele gömülür.
//! Yoksa kernel geçici yazı logosunu çizer.

use std::{env, fs, io::BufReader, path::Path};

fn main() {
    let dir = env::var("CARGO_MANIFEST_DIR").unwrap();
    println!("cargo:rustc-link-arg=-T{dir}/linker-x86_64.ld");
    println!("cargo:rerun-if-changed=linker-x86_64.ld");

    let logo = Path::new(&dir).join("assets/boot-logo.png");
    println!("cargo:rerun-if-changed={}", logo.display());

    let out = Path::new(&env::var("OUT_DIR").unwrap()).to_path_buf();
    let (w, h, rgba) = if logo.exists() { decode(&logo) } else { (0, 0, Vec::new()) };

    fs::write(out.join("logo.rgba"), &rgba).unwrap();
    fs::write(
        out.join("logo.rs"),
        format!(
            "pub const WIDTH: usize = {w};\n\
             pub const HEIGHT: usize = {h};\n\
             pub static RGBA: &[u8] = include_bytes!(concat!(env!(\"OUT_DIR\"), \"/logo.rgba\"));\n"
        ),
    )
    .unwrap();
}

fn decode(path: &Path) -> (usize, usize, Vec<u8>) {
    let file = fs::File::open(path).expect("boot-logo.png açılamadı");
    let mut dec = png::Decoder::new(BufReader::new(file));
    dec.set_transformations(png::Transformations::normalize_to_color8());
    let mut reader = dec.read_info().expect("boot-logo.png okunamadı");
    let mut buf = vec![0; reader.output_buffer_size().expect("logo çok büyük")];
    let info = reader.next_frame(&mut buf).expect("boot-logo.png çözülemedi");
    let px = &buf[..info.buffer_size()];

    let rgba: Vec<u8> = match info.color_type {
        png::ColorType::Rgba => px.to_vec(),
        png::ColorType::Rgb => px.chunks(3).flat_map(|p| [p[0], p[1], p[2], 255]).collect(),
        png::ColorType::GrayscaleAlpha => px.chunks(2).flat_map(|p| [p[0], p[0], p[0], p[1]]).collect(),
        png::ColorType::Grayscale => px.iter().flat_map(|&g| [g, g, g, 255]).collect(),
        png::ColorType::Indexed => panic!("paletli PNG beklenmiyordu"),
    };
    (info.width as usize, info.height as usize, rgba)
}
