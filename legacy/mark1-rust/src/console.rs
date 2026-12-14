//! Ekran: çizim temel öğeleri, sessiz açılış (logo + animasyonlu ilerleme çubuğu),
//! ayrıntılı log modu ve çökme ekranı.
//!
//! Varsayılan sessiz: kullanıcı log görmez (macOS gibi). Kernel komut satırına
//! `verbose` verilirse loglar ekrana da yazılır. Loglar her durumda seri porta
//! ve bellekteki günlüğe (F1) gider.

use core::fmt::{self, Write};
use limine::framebuffer::Framebuffer;
use noto_sans_mono_bitmap::{get_raster, get_raster_width, FontWeight, RasterHeight};
use spin::Mutex;

use crate::time;

mod logo {
    include!(concat!(env!("OUT_DIR"), "/logo.rs"));
}

pub use noto_sans_mono_bitmap::{FontWeight as Weight, RasterHeight as Size};

const LOG_SIZE: RasterHeight = RasterHeight::Size16;
const LINE_GAP: usize = 4;
const MARGIN: usize = 32;

/// Renkler 0xRRGGBB.
pub const BG: u32 = 0x000000;
pub const FG: u32 = 0xF2F2F2;
pub const DIM: u32 = 0x8A8A8E;
pub const FAINT: u32 = 0x48484A;
pub const SURFACE: u32 = 0x1C1C1E;
pub const TRACK: u32 = 0x3A3A3C;

const BAR_W: usize = 220;
const BAR_H: usize = 6;
/// Çubuğun %1 ilerlemesi için animasyon süresi (ms). 100% ≈ 2.2 sn.
const MS_PER_PCT: u64 = 22;

pub struct Screen {
    addr: *mut u8,
    width: usize,
    height: usize,
    pitch: usize,
    bytes_pp: usize,
    shifts: (u8, u8, u8),
    verbose: bool,
    x: usize,
    y: usize,
    fg: u32,
    logo_bottom: usize,
    bar_y: usize,
    progress: usize,
}

// Framebuffer işaretçisi sadece kilit altında kullanılır.
unsafe impl Send for Screen {}

static SCREEN: Mutex<Option<Screen>> = Mutex::new(None);

/// Ekrana kilitli erişim. Kapanış içinde kprintln çağırmayın (kilitlenir).
pub fn with<R>(f: impl FnOnce(&mut Screen) -> R) -> Option<R> {
    x86_64::instructions::interrupts::without_interrupts(|| SCREEN.lock().as_mut().map(f))
}

impl Screen {
    pub fn width(&self) -> usize {
        self.width
    }

    pub fn height(&self) -> usize {
        self.height
    }

    pub fn put(&mut self, x: usize, y: usize, rgb: u32) {
        if x >= self.width || y >= self.height {
            return;
        }
        let (r, g, b) = ((rgb >> 16) & 0xFF, (rgb >> 8) & 0xFF, rgb & 0xFF);
        let px = (r << self.shifts.0) | (g << self.shifts.1) | (b << self.shifts.2);
        let off = y * self.pitch + x * self.bytes_pp;
        unsafe {
            let p = self.addr.add(off);
            match self.bytes_pp {
                4 => (p as *mut u32).write_volatile(px),
                3 => {
                    p.write_volatile(px as u8);
                    p.add(1).write_volatile((px >> 8) as u8);
                    p.add(2).write_volatile((px >> 16) as u8);
                }
                _ => {}
            }
        }
    }

    pub fn fill(&mut self, x0: usize, y0: usize, w: usize, h: usize, rgb: u32) {
        for y in y0..(y0 + h).min(self.height) {
            for x in x0..(x0 + w).min(self.width) {
                self.put(x, y, rgb);
            }
        }
    }

    pub fn clear(&mut self) {
        let (w, h) = (self.width, self.height);
        self.fill(0, 0, w, h, BG);
    }

    /// Köşeleri yuvarlatılmış, kenarları yumuşatılmış dikdörtgen. `bg` kenar karışımı için.
    pub fn round_rect(&mut self, x0: usize, y0: usize, w: usize, h: usize, r: usize, rgb: u32, bg: u32) {
        if w == 0 || h == 0 {
            return;
        }
        // Çeyrek piksel biriminde çalış; her piksel 2×2 alt örnekle kaplanır.
        let (w4, h4) = (w as i32 * 4, h as i32 * 4);
        let r4 = (r.min(w / 2).min(h / 2) as i32) * 4;
        for dy in 0..h as i32 {
            for dx in 0..w as i32 {
                let mut cover = 0;
                for sy in [1, 3] {
                    for sx in [1, 3] {
                        let (px, py) = (dx * 4 + sx, dy * 4 + sy);
                        let cx = px.clamp(r4, w4 - r4);
                        let cy = py.clamp(r4, h4 - r4);
                        let (ddx, ddy) = (px - cx, py - cy);
                        if ddx * ddx + ddy * ddy <= r4 * r4 {
                            cover += 1;
                        }
                    }
                }
                if cover > 0 {
                    let c = blend(bg, rgb, (cover * 255 / 4) as u8);
                    self.put(x0 + dx as usize, y0 + dy as usize, c);
                }
            }
        }
    }

    fn glyph(&mut self, c: char, x: usize, y: usize, weight: FontWeight, size: RasterHeight, fg: u32, bg: u32) -> usize {
        let r = get_raster(c, weight, size).or_else(|| get_raster('?', weight, size));
        let Some(r) = r else { return 0 };
        for (dy, row) in r.rows().enumerate() {
            for (dx, &a) in row.iter().enumerate() {
                if a != 0 {
                    self.put(x + dx, y + dy, blend(bg, fg, a));
                }
            }
        }
        r.width()
    }

    pub fn text_width(s: &str, weight: FontWeight, size: RasterHeight) -> usize {
        s.chars().count() * get_raster_width(weight, size)
    }

    /// Yazı çizer, genişliği döndürür. `bg` kenar yumuşatma için arka plan rengi.
    pub fn text_on(&mut self, s: &str, x: usize, y: usize, weight: FontWeight, size: RasterHeight, fg: u32, bg: u32) -> usize {
        let mut cx = x;
        for c in s.chars() {
            if cx >= self.width {
                break;
            }
            cx += self.glyph(c, cx, y, weight, size, fg, bg);
        }
        cx - x
    }

    pub fn text(&mut self, s: &str, x: usize, y: usize, weight: FontWeight, size: RasterHeight, fg: u32) -> usize {
        self.text_on(s, x, y, weight, size, fg, BG)
    }

    pub fn centered(&mut self, s: &str, y: usize, weight: FontWeight, size: RasterHeight, fg: u32) {
        let w = Self::text_width(s, weight, size);
        let x = self.width.saturating_sub(w) / 2;
        self.text(s, x, y, weight, size, fg);
    }

    /// Logoyu ekranın ortasına (biraz yukarı) çizer; logonun alt kenarını döndürür.
    pub fn draw_logo(&mut self) -> usize {
        let cy = self.height * 44 / 100;
        if logo::WIDTH == 0 {
            let size = RasterHeight::Size32;
            let y = cy - size.val() / 2;
            self.centered("AngoraOS", y, FontWeight::Bold, size, FG);
            self.logo_bottom = y + size.val();
            return self.logo_bottom;
        }

        // Büyük logoları ekranın ~%22 yüksekliğine sığacak şekilde tam sayı oranla küçült.
        let max_h = (self.height * 22 / 100).max(1);
        let scale = logo::HEIGHT.div_ceil(max_h).max(1);
        let (w, h) = (logo::WIDTH / scale, logo::HEIGHT / scale);
        let x0 = self.width.saturating_sub(w) / 2;
        let y0 = cy.saturating_sub(h / 2);

        for y in 0..h {
            for x in 0..w {
                // scale×scale kutu ortalaması (yumuşak küçültme).
                let (mut r, mut g, mut b, mut a) = (0u32, 0u32, 0u32, 0u32);
                for sy in 0..scale {
                    for sx in 0..scale {
                        let i = ((y * scale + sy) * logo::WIDTH + (x * scale + sx)) * 4;
                        let pa = logo::RGBA[i + 3] as u32;
                        r += logo::RGBA[i] as u32 * pa;
                        g += logo::RGBA[i + 1] as u32 * pa;
                        b += logo::RGBA[i + 2] as u32 * pa;
                        a += pa;
                    }
                }
                if a == 0 {
                    continue;
                }
                let n = (scale * scale) as u32;
                let rgb = ((r / a) << 16) | ((g / a) << 8) | (b / a);
                self.put(x0 + x, y0 + y, blend(BG, rgb, (a / n) as u8));
            }
        }
        self.logo_bottom = y0 + h;
        self.logo_bottom
    }

    pub fn logo_bottom(&self) -> usize {
        self.logo_bottom
    }

    /// İlerleme çubuğunu `permille` (0–1000) doluluğuyla çizer.
    fn draw_bar(&mut self, permille: usize) {
        let x0 = (self.width - BAR_W) / 2;
        let y0 = self.bar_y;
        self.fill(x0, y0, BAR_W, BAR_H, BG);
        self.round_rect(x0, y0, BAR_W, BAR_H, BAR_H / 2, TRACK, BG);
        let fw = BAR_W * permille / 1000;
        if fw >= BAR_H {
            self.round_rect(x0, y0, fw, BAR_H, BAR_H / 2, FG, TRACK);
        }
    }

    pub fn is_verbose(&self) -> bool {
        self.verbose
    }

    fn line_h() -> usize {
        LOG_SIZE.val() + LINE_GAP
    }

    fn newline(&mut self) {
        self.x = MARGIN;
        self.y += Self::line_h();
        if self.y + Self::line_h() > self.height {
            self.clear();
            self.y = MARGIN;
        }
    }

    fn write_char(&mut self, c: char) {
        match c {
            '\n' => self.newline(),
            '\r' => self.x = MARGIN,
            c => {
                let cw = get_raster_width(FontWeight::Regular, LOG_SIZE);
                if self.x + cw > self.width - MARGIN {
                    self.newline();
                }
                let fg = self.fg;
                self.x += self.glyph(c, self.x, self.y, FontWeight::Regular, LOG_SIZE, fg, BG);
            }
        }
    }
}

impl Write for Screen {
    fn write_str(&mut self, s: &str) -> fmt::Result {
        for c in s.chars() {
            self.write_char(c);
        }
        Ok(())
    }
}

/// Alfa karışımı: a=0 → bg, a=255 → fg.
pub fn blend(bg: u32, fg: u32, a: u8) -> u32 {
    let a = a as u32;
    let ch = |s: u32| {
        let b = (bg >> s) & 0xFF;
        let f = (fg >> s) & 0xFF;
        ((f * a + b * (255 - a)) / 255) << s
    };
    ch(16) | ch(8) | ch(0)
}

/// Ekranı hazırlar: sessiz modda logo + boş ilerleme çubuğu, ayrıntılı modda boş log ekranı.
pub fn init(fb: &Framebuffer, verbose: bool) {
    let mut s = Screen {
        addr: fb.address() as *mut u8,
        width: fb.width as usize,
        height: fb.height as usize,
        pitch: fb.pitch as usize,
        bytes_pp: (fb.bpp as usize).div_ceil(8),
        shifts: (fb.red_mask_shift, fb.green_mask_shift, fb.blue_mask_shift),
        verbose,
        x: MARGIN,
        y: MARGIN,
        fg: FG,
        logo_bottom: 0,
        bar_y: 0,
        progress: 0,
    };
    s.clear();
    if !verbose {
        let logo_bottom = s.draw_logo();
        s.bar_y = logo_bottom + s.height * 7 / 100;
        s.draw_bar(0);
    }
    *SCREEN.lock() = Some(s);
}

/// Açılış ilerlemesi (0–100). Sessiz modda çubuk mevcut değerden hedefe akıcı ilerler.
pub fn progress(pct: usize) {
    let Some((from, verbose)) = with(|s| (s.progress, s.verbose)) else { return };
    let to = pct.min(100);
    if verbose || to <= from {
        return;
    }
    let dur = (to - from) as u64 * MS_PER_PCT;
    let start = time::uptime_ms();
    loop {
        let t = (time::uptime_ms() - start).min(dur);
        // Yumuşak yavaşlama (ease-out): ilk hızlı, sona doğru yavaş.
        let k = t * 1000 / dur.max(1); // 0..1000
        let eased = 1000 - (1000 - k) * (1000 - k) / 1000;
        let permille = from * 10 + (to - from) * eased as usize / 100;
        with(|s| s.draw_bar(permille));
        if t >= dur {
            break;
        }
        crate::ui::boot_poll();
        time::sleep_ms(16);
    }
    with(|s| s.progress = to);
}

#[doc(hidden)]
pub fn _print(args: fmt::Arguments) {
    with(|s| {
        if s.verbose {
            let _ = s.write_fmt(args);
        }
    });
}

/// Çökme ekranı. Kullanıcıya sade bir mesaj; ayrıntılar seri portta ve günlükte.
/// Panikte kilit tutuluyor olabilir; beklemeden dene.
pub fn panic_screen(info: &core::panic::PanicInfo) {
    let Some(mut guard) = SCREEN.try_lock() else { return };
    let Some(s) = guard.as_mut() else { return };

    if s.verbose {
        s.fg = 0xFF6B6B;
        let _ = write!(s, "\nPANIC: {}\n", info);
        return;
    }

    s.clear();
    let y = s.height * 40 / 100;
    s.centered("AngoraOS bir sorunla karşılaştı.", y, FontWeight::Bold, RasterHeight::Size16, FG);
    s.centered(
        "Yeniden başlatmak için güç düğmesine basılı tutun.",
        y + 32,
        FontWeight::Regular,
        RasterHeight::Size16,
        DIM,
    );
    if let Some(loc) = info.location() {
        let mut buf = [0u8; 96];
        let mut wr = BufWriter::new(&mut buf);
        let _ = write!(wr, "{}:{}", loc.file(), loc.line());
        let s2 = wr.as_str();
        let w = Screen::text_width(s2, FontWeight::Regular, RasterHeight::Size16);
        let x = s.width.saturating_sub(w) / 2;
        let mut tmp = [0u8; 96];
        let n = s2.len().min(96);
        tmp[..n].copy_from_slice(&s2.as_bytes()[..n]);
        if let Ok(t) = core::str::from_utf8(&tmp[..n]) {
            s.text(t, x, y + 72, FontWeight::Regular, RasterHeight::Size16, TRACK);
        }
    }
}

/// Yığın üzerinde küçük biçimlendirme tamponu (heap yokken).
pub struct BufWriter<'a> {
    buf: &'a mut [u8],
    len: usize,
}

impl<'a> BufWriter<'a> {
    pub fn new(buf: &'a mut [u8]) -> Self {
        Self { buf, len: 0 }
    }

    pub fn as_str(&self) -> &str {
        // Kesme çok baytlı karakterin ortasına denk gelebilir; geçerli öneki al.
        match core::str::from_utf8(&self.buf[..self.len]) {
            Ok(s) => s,
            Err(e) => core::str::from_utf8(&self.buf[..e.valid_up_to()]).unwrap_or(""),
        }
    }
}

impl Write for BufWriter<'_> {
    fn write_str(&mut self, s: &str) -> fmt::Result {
        let n = s.len().min(self.buf.len() - self.len);
        self.buf[self.len..self.len + n].copy_from_slice(&s.as_bytes()[..n]);
        self.len += n;
        Ok(())
    }
}
