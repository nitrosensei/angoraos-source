//! Arayüz akışı:
//!
//!   Açılış   : logo + ilerleme çubuğu + altta F1/F2/F3 kısayolları. Bu sırada basılan
//!              tuş not edilir; açılış bitince o sayfa açılır.
//!   Giriş    : açılış bitince sadece logo kalır, "Hoş geldiniz" ekranıyla oturum açılır.
//!              Hesap/parola ayarları masaüstü ortamıyla gelecek. Açılışta parola yalnızca
//!              disk şifreleme (BitLocker benzeri) açıksa sorulacak.
//!   Masaüstü : menü çubuğu (saat) + dock. F1 Günlük, F2 Araçlar, F3 Sistem, F4 Yeniden başlat.
//!   Sayfalar : Esc ile geri (oturum açıksa masaüstüne, değilse girişe).

use core::fmt::Write;
use spin::Mutex;

use crate::console::{self, BufWriter, Screen, Size, Weight, BG, DIM, FAINT, FG, SURFACE, TRACK};
use crate::keyboard::{self, Key};
use crate::{log, rtc, time};

#[derive(Clone, Copy, PartialEq, Eq)]
enum View {
    Boot,
    Welcome,
    Desktop,
    Log,
    Tools,
    MemMap,
    Cpu,
    Colors,
    Keys,
    System,
}

struct State {
    view: View,
    logged_in: bool,
    /// Açılış sırasında F tuşuyla istenen sayfa.
    pending: Option<View>,
    tool_sel: usize,
    last_tick: u64,
}

static STATE: Mutex<State> = Mutex::new(State {
    view: View::Boot,
    logged_in: false,
    pending: None,
    tool_sel: 0,
    last_tick: 0,
});

const PAD_X: usize = 64;
const TITLE_Y: usize = 56;
const BODY_Y: usize = 150;
const LINE_H: usize = 26;
const KEY_COL: usize = 240;
const OK: u32 = 0x30D158;
const WARN: u32 = 0xFF9F0A;
const ACCENT: u32 = 0x5E5CE6;
const MENUBAR_H: usize = 30;

const TOOLS: [(&str, &str); 4] = [
    ("Bellek haritası", "Önyükleyicinin bildirdiği fiziksel bellek bölgeleri"),
    ("İşlemci", "CPUID: üretici, model, özellikler, saat hızı"),
    ("Ekran testi", "Renk paleti, gri tonlar ve gradyanlar"),
    ("Klavye testi", "Basılan tuşların tarama kodları"),
];

/// Küçük biçimlendirme yardımcısı: yığındaki tampona yazar.
macro_rules! sfmt {
    ($buf:expr, $($arg:tt)*) => {{
        let mut w = BufWriter::new(&mut $buf);
        let _ = write!(w, $($arg)*);
        let n = w.as_str().len();
        core::str::from_utf8(&$buf[..n]).unwrap_or("")
    }};
}

// ── Hesap ────────────────────────────────────────────────────
// Hesap ve parola ayarları masaüstü ortamıyla gelecek. Şimdilik ad kernel komut
// satırından (user=<ad>) okunur, varsayılan "Emre". Açılışta parola yalnızca disk
// şifreleme açıksa (kilit açma ekranı) sorulacak.

fn user_name() -> &'static str {
    let cmd = crate::CMDLINE.response().map(|r| r.cmdline()).unwrap_or("");
    cmd.split_whitespace()
        .find_map(|a| a.strip_prefix("user="))
        .filter(|n| !n.is_empty())
        .unwrap_or("Emre")
}

// ── Açılış ───────────────────────────────────────────────────

const BOOT_HINTS: [(&str, &str, View); 3] =
    [("F1", "Günlük", View::Log), ("F2", "Araçlar", View::Tools), ("F3", "Sistem", View::System)];

/// Açılış ekranının altındaki kısayollar (sessiz modda, çubukla birlikte).
pub fn boot_hints() {
    let pending = STATE.lock().pending;
    console::with(|s| {
        if s.is_verbose() {
            return;
        }
        let items: [(&str, &str, bool); 3] =
            BOOT_HINTS.map(|(k, l, v)| (k, l, pending == Some(v)));
        hint_bar(s, &items, BG);
    });
}

/// Açılış animasyonu sırasında çağrılır: F tuşlarını not eder.
pub fn boot_poll() {
    let Some(k) = keyboard::poll() else { return };
    let want = match k {
        Key::F(n @ 1..=3) => Some(BOOT_HINTS[n as usize - 1].2),
        _ => None,
    };
    if want.is_some() {
        STATE.lock().pending = want;
        boot_hints();
    }
}

/// Açılış bitti: kısayolları kaldır, sadece logo kalsın; sonra istenen sayfa ya da giriş.
pub fn start() {
    let verbose = console::with(|s| s.is_verbose()).unwrap_or(false);
    if !verbose {
        console::with(|s| {
            s.clear();
            s.draw_logo();
        });
        time::sleep_ms(700);
    }
    while let Some(k) = keyboard::poll() {
        if let Key::F(n @ 1..=3) = k {
            STATE.lock().pending = Some(BOOT_HINTS[n as usize - 1].2);
        }
    }
    let pending = STATE.lock().pending.take();
    match pending {
        Some(v) => show(v),
        None => login(),
    }
}

// ── Giriş ────────────────────────────────────────────────────

fn login() {
    // Disk şifreleme gelince: şifreli diskte burada kilit açma (parola) ekranı.
    welcome();
}

/// "Hoş geldiniz" ekranı: avatar, ad, dönen gösterge. Sonra masaüstü.
fn welcome() {
    STATE.lock().view = View::Welcome;
    let (cx, spin_y) = console::with(|s| {
        wallpaper(s);
        let y = s.height() * 34 / 100;
        avatar(s, y);
        let name_y = y + 128;
        centered_on_wall(s, user_name(), name_y, Weight::Bold, Size::Size32, FG);
        centered_on_wall(s, "Hoş geldiniz", name_y + 52, Weight::Regular, Size::Size16, DIM);
        (s.width() / 2, name_y + 110)
    })
    .unwrap_or((0, 0));

    let start = time::uptime_ms();
    let mut frame = 0;
    while time::uptime_ms() - start < 2200 {
        console::with(|s| spinner(s, cx, spin_y, frame));
        frame += 1;
        time::sleep_ms(80);
        while keyboard::poll().is_some() {}
    }
    STATE.lock().logged_in = true;
    show(View::Desktop);
}

// ── Masaüstü ─────────────────────────────────────────────────

const DOCK: [(&str, &str, u32); 4] = [
    ("F1", "Günlük", 0x0A84FF),
    ("F2", "Araçlar", 0xFF9F0A),
    ("F3", "Sistem", 0x30D158),
    ("F4", "Yeniden başlat", 0xFF453A),
];

fn page_desktop(s: &mut Screen) {
    wallpaper(s);
    menubar(s);
    dock(s);
}

fn menubar(s: &mut Screen) {
    let bar = 0x14161D;
    let w = s.width();
    s.fill(0, 0, w, MENUBAR_H, bar);
    s.text_on("AngoraOS", 16, 7, Weight::Bold, Size::Size16, FG, bar);
    let mut b = [0u8; 48];
    let name = sfmt!(b, "{}", user_name());
    s.text_on(name, 120, 7, Weight::Regular, Size::Size16, DIM, bar);
    clock(s);
}

fn clock(s: &mut Screen) {
    let bar = 0x14161D;
    let t = rtc::now();
    let mut b = [0u8; 48];
    let txt = sfmt!(
        b,
        "{} {} {}  {:02}:{:02}",
        rtc::DAYS_SHORT[rtc::weekday(&t)],
        t.day,
        rtc::MONTHS_SHORT[(t.month - 1) as usize],
        t.hour,
        t.minute
    );
    let tw = Screen::text_width(txt, Weight::Regular, Size::Size16);
    let w = s.width();
    s.fill(w - 260, 0, 260, MENUBAR_H, bar);
    s.text_on(txt, w - tw - 16, 7, Weight::Regular, Size::Size16, FG, bar);
}

fn dock(s: &mut Screen) {
    let icon = 56;
    let gap = 28;
    let n = DOCK.len();
    let dock_w = n * icon + (n - 1) * gap + 48;
    let dock_h = icon + 52;
    let x0 = (s.width() - dock_w) / 2;
    let y0 = s.height() - dock_h - 16;
    let under = wall_color(s, y0 + dock_h / 2);
    let panel = 0x22252E;
    s.round_rect(x0, y0, dock_w, dock_h, 20, panel, under);
    for (i, (key, label, color)) in DOCK.iter().enumerate() {
        let x = x0 + 24 + i * (icon + gap);
        let y = y0 + 12;
        s.round_rect(x, y, icon, icon, 14, *color, panel);
        let kw = Screen::text_width(key, Weight::Bold, Size::Size16);
        s.text_on(key, x + (icon - kw) / 2, y + 19, Weight::Bold, Size::Size16, 0xFFFFFF, *color);
        // Etiket: simgenin altında, dar alana sığmazsa kısaltılmış haliyle
        let short = if label.len() > 9 { "Yeniden" } else { label };
        let lw = Screen::text_width(short, Weight::Regular, Size::Size16);
        let lx = (x + icon / 2).saturating_sub(lw / 2);
        s.text_on(short, lx, y + icon + 6, Weight::Regular, Size::Size16, DIM, panel);
    }
}

// ── Duvar kâğıdı, avatar, gösterge ───────────────────────────

/// Dikey gradyan: lacivertten siyaha.
fn wall_color(s: &Screen, y: usize) -> u32 {
    let h = s.height().max(1);
    let k = (y.min(h) * 255 / h) as u8;
    console::blend(0x1A2238, 0x050608, k)
}

fn wallpaper(s: &mut Screen) {
    let w = s.width();
    for y in 0..s.height() {
        let c = wall_color(s, y);
        s.fill(0, y, w, 1, c);
    }
}

fn centered_on_wall(s: &mut Screen, t: &str, y: usize, wt: Weight, sz: Size, fg: u32) {
    let w = Screen::text_width(t, wt, sz);
    let bg = wall_color(s, y + sz.val() / 2);
    s.text_on(t, (s.width().saturating_sub(w)) / 2, y, wt, sz, fg, bg);
}

fn avatar(s: &mut Screen, y: usize) {
    let d = 104;
    let x = (s.width() - d) / 2;
    let bg = wall_color(s, y + d / 2);
    s.round_rect(x - 3, y - 3, d + 6, d + 6, (d + 6) / 2, 0x3A3F55, bg);
    s.round_rect(x, y, d, d, d / 2, ACCENT, 0x3A3F55);
    let mut b = [0u8; 8];
    let initial = user_name().chars().next().unwrap_or('?');
    let txt = sfmt!(b, "{}", initial.to_uppercase().next().unwrap_or(initial));
    let tw = Screen::text_width(txt, Weight::Bold, Size::Size32);
    s.text_on(txt, x + (d - tw) / 2, y + (d - 32) / 2, Weight::Bold, Size::Size32, 0xFFFFFF, ACCENT);
}

/// 12 noktalı dönen gösterge (birim çember, ×1000).
const RING: [(i32, i32); 12] = [
    (0, -1000), (500, -866), (866, -500), (1000, 0), (866, 500), (500, 866),
    (0, 1000), (-500, 866), (-866, 500), (-1000, 0), (-866, -500), (-500, -866),
];

fn spinner(s: &mut Screen, cx: usize, cy: usize, frame: usize) {
    let r = 16;
    let dot = 6;
    let bg = wall_color(s, cy);
    s.fill(cx - r - dot, cy - r - dot, 2 * (r + dot), 2 * (r + dot), bg);
    for (i, (dx, dy)) in RING.iter().enumerate() {
        let age = (frame + 12 - i) % 12; // 0 = en parlak
        let a = 255usize.saturating_sub(age * 20) as u8;
        let c = console::blend(bg, FG, a.max(40));
        let x = (cx as i32 + dx * r as i32 / 1000) as usize - dot / 2;
        let y = (cy as i32 + dy * r as i32 / 1000) as usize - dot / 2;
        s.round_rect(x, y, dot, dot, dot / 2, c, bg);
    }
}

// ── Klavye ve döngü ──────────────────────────────────────────

pub fn key(k: Key) {
    let (view, logged_in) = {
        let st = STATE.lock();
        (st.view, st.logged_in)
    };

    if view == View::Welcome {
        return;
    }

    let next = match k {
        Key::F(1) => Some(View::Log),
        Key::F(2) => Some(View::Tools),
        Key::F(3) => Some(View::System),
        Key::F(4) => reboot(),
        Key::Esc => match view {
            View::MemMap | View::Cpu | View::Colors | View::Keys => Some(View::Tools),
            View::Desktop => None,
            _ if logged_in => Some(View::Desktop),
            _ => {
                login();
                return;
            }
        },
        _ => None,
    };
    if let Some(v) = next {
        show(v);
        return;
    }

    match (view, k) {
        (View::Tools, Key::Up) => move_sel(-1),
        (View::Tools, Key::Down) => move_sel(1),
        (View::Tools, Key::Digit(d)) if (1..=TOOLS.len() as u8).contains(&d) => open_tool(d as usize - 1),
        (View::Tools, Key::Enter) => {
            let sel = STATE.lock().tool_sel;
            open_tool(sel);
        }
        (View::Keys, k) => key_test(k),
        _ => {}
    }
}

/// Ana döngüden sık çağrılır: canlı değerleri (saat, çalışma süresi) günceller.
pub fn tick() {
    let now = time::uptime_ms() / 1000;
    let view = {
        let mut st = STATE.lock();
        if st.last_tick == now {
            return;
        }
        st.last_tick = now;
        st.view
    };
    match view {
        View::System => {
            console::with(|s| uptime_line(s));
        }
        View::Desktop => {
            console::with(|s| clock(s));
        }
        _ => {}
    }
}

fn show(v: View) {
    STATE.lock().view = v;
    console::with(|s| {
        s.clear();
        match v {
            View::Boot => {
                s.draw_logo();
            }
            View::Welcome => {}
            View::Desktop => page_desktop(s),
            View::Log => page_log(s),
            View::Tools => page_tools(s),
            View::MemMap => page_memmap(s),
            View::Cpu => page_cpu(s),
            View::Colors => page_colors(s),
            View::Keys => page_keys(s),
            View::System => page_system(s),
        }
        if !matches!(v, View::Welcome | View::Desktop | View::Boot) {
            page_footer(s, v);
        }
    });
}

/// Kısayol çubuğu: (tuş, etiket, etkin mi).
fn hint_bar(s: &mut Screen, items: &[(&str, &str, bool)], bg: u32) {
    let size = Size::Size16;
    let cap_h = 24;
    let gap_in = 10;
    let gap_out = 32;
    let total: usize = items
        .iter()
        .map(|(k, l, _)| Screen::text_width(k, Weight::Bold, size) + 16 + gap_in + Screen::text_width(l, Weight::Regular, size))
        .sum::<usize>()
        + gap_out * (items.len().saturating_sub(1));

    let y = s.height() - 64;
    let w = s.width();
    s.fill(0, y - 8, w, cap_h + 16, bg);
    let mut x = s.width().saturating_sub(total) / 2;
    for (k, label, active) in items {
        let kw = Screen::text_width(k, Weight::Bold, size);
        let cap = if *active { TRACK } else { SURFACE };
        s.round_rect(x, y, kw + 16, cap_h, 6, cap, bg);
        s.text_on(k, x + 8, y + 3, Weight::Bold, size, FG, cap);
        x += kw + 16 + gap_in;
        x += s.text_on(label, x, y + 3, Weight::Regular, size, if *active { FG } else { DIM }, bg);
        x += gap_out;
    }
}

/// Sayfaların altı: geri dönüş ve diğer sayfalar.
fn page_footer(s: &mut Screen, v: View) {
    let back = if matches!(v, View::MemMap | View::Cpu | View::Colors | View::Keys) {
        "Araçlar"
    } else if STATE.lock().logged_in {
        "Masaüstü"
    } else {
        "Giriş"
    };
    let items = [
        ("Esc", back, false),
        ("F1", "Günlük", v == View::Log),
        ("F2", "Araçlar", matches!(v, View::Tools | View::MemMap | View::Cpu | View::Colors | View::Keys)),
        ("F3", "Sistem", v == View::System),
        ("F4", "Yeniden başlat", false),
    ];
    hint_bar(s, &items, BG);
}

fn title(s: &mut Screen, t: &str, sub: &str) {
    s.text(t, PAD_X, TITLE_Y, Weight::Bold, Size::Size32, FG);
    s.text(sub, PAD_X, TITLE_Y + 46, Weight::Regular, Size::Size16, DIM);
    let w = s.width() - 2 * PAD_X;
    s.fill(PAD_X, BODY_Y - 22, w, 1, FAINT);
}

fn kv(s: &mut Screen, y: usize, k: &str, v: &str) {
    s.text(k, PAD_X, y, Weight::Regular, Size::Size16, DIM);
    s.text(v, PAD_X + KEY_COL, y, Weight::Regular, Size::Size16, FG);
}

fn body_lines(s: &Screen) -> usize {
    (s.height() - 64 - 24 - BODY_Y) / LINE_H
}

// ── Sayfalar ─────────────────────────────────────────────────

fn page_log(s: &mut Screen) {
    title(s, "Günlük", "Açılış kayıtları · en yeniler altta");
    let max = (s.height() - 64 - 24 - BODY_Y) / 22;
    let mut y = BODY_Y;
    log::last_lines(max, |line| {
        let col = if line.contains("[!!]") || line.contains("PANIC") { WARN } else { FG };
        if let Some(i) = line.find("[ok]") {
            let x = PAD_X + s.text(&line[..i], PAD_X, y, Weight::Regular, Size::Size16, FG);
            let x = x + s.text("[ok]", x, y, Weight::Bold, Size::Size16, OK);
            s.text(&line[i + 4..], x, y, Weight::Regular, Size::Size16, FG);
        } else {
            s.text(line, PAD_X, y, Weight::Regular, Size::Size16, col);
        }
        y += 22;
    });
}

fn page_tools(s: &mut Screen) {
    title(s, "Araçlar", "Seçmek için 1-4 ya da ok tuşları ve Enter");
    let sel = STATE.lock().tool_sel;
    for (i, (name, desc)) in TOOLS.iter().enumerate() {
        tool_row(s, i, name, desc, i == sel);
    }
}

fn tool_row(s: &mut Screen, i: usize, name: &str, desc: &str, selected: bool) {
    let y = BODY_Y + i * 64;
    let w = s.width() - 2 * PAD_X;
    let bg = if selected { SURFACE } else { BG };
    s.fill(PAD_X - 16, y - 12, w + 32, 56, BG);
    if selected {
        s.round_rect(PAD_X - 16, y - 12, w + 32, 56, 12, SURFACE, BG);
    }
    let mut nb = [0u8; 4];
    let num = sfmt!(nb, "{}", i + 1);
    s.text_on(num, PAD_X, y, Weight::Bold, Size::Size16, DIM, bg);
    s.text_on(name, PAD_X + 32, y, Weight::Bold, Size::Size16, FG, bg);
    s.text_on(desc, PAD_X + 32, y + 22, Weight::Regular, Size::Size16, DIM, bg);
}

fn move_sel(d: isize) {
    let (old, new) = {
        let mut st = STATE.lock();
        let old = st.tool_sel;
        st.tool_sel = (old as isize + d).rem_euclid(TOOLS.len() as isize) as usize;
        (old, st.tool_sel)
    };
    console::with(|s| {
        tool_row(s, old, TOOLS[old].0, TOOLS[old].1, false);
        tool_row(s, new, TOOLS[new].0, TOOLS[new].1, true);
    });
}

fn open_tool(i: usize) {
    STATE.lock().tool_sel = i;
    show(match i {
        0 => View::MemMap,
        1 => View::Cpu,
        2 => View::Colors,
        _ => View::Keys,
    });
}

fn page_memmap(s: &mut Screen) {
    use limine::memmap::*;
    title(s, "Bellek haritası", "Önyükleyicinin bildirdiği fiziksel bellek bölgeleri");
    let Some(map) = crate::MEMMAP.response() else {
        s.text("Bellek haritası alınamadı.", PAD_X, BODY_Y, Weight::Regular, Size::Size16, WARN);
        return;
    };
    let cols = [PAD_X, PAD_X + 220, PAD_X + 400];
    let mut y = BODY_Y;
    for (i, h) in ["Başlangıç", "Boyut", "Tür"].iter().enumerate() {
        s.text(h, cols[i], y, Weight::Bold, Size::Size16, DIM);
    }
    y += LINE_H + 4;
    let max = body_lines(s).saturating_sub(2);
    let entries = map.entries();
    for e in entries.iter().take(max) {
        let (name, col) = match e.type_ {
            MEMMAP_USABLE => ("Kullanılabilir", OK),
            MEMMAP_RESERVED => ("Ayrılmış", DIM),
            MEMMAP_ACPI_RECLAIMABLE => ("ACPI (geri alınabilir)", FG),
            MEMMAP_ACPI_NVS => ("ACPI NVS", DIM),
            MEMMAP_BAD_MEMORY => ("Bozuk bellek", WARN),
            MEMMAP_BOOTLOADER_RECLAIMABLE => ("Önyükleyici (geri alınabilir)", FG),
            MEMMAP_EXECUTABLE_AND_MODULES => ("Kernel", FG),
            MEMMAP_FRAMEBUFFER => ("Ekran belleği", FG),
            _ => ("Diğer", DIM),
        };
        let mut b1 = [0u8; 24];
        let mut b2 = [0u8; 24];
        s.text(sfmt!(b1, "{:#014x}", e.base), cols[0], y, Weight::Regular, Size::Size16, FG);
        s.text(size_str(&mut b2, e.length), cols[1], y, Weight::Regular, Size::Size16, FG);
        s.text(name, cols[2], y, Weight::Regular, Size::Size16, col);
        y += LINE_H;
    }
    if entries.len() > max {
        let mut b = [0u8; 48];
        s.text(sfmt!(b, "... ve {} bölge daha", entries.len() - max), PAD_X, y, Weight::Regular, Size::Size16, DIM);
    }
}

fn size_str(buf: &mut [u8; 24], n: u64) -> &str {
    const K: u64 = 1024;
    if n >= K * K * K {
        sfmt!(*buf, "{}.{} GiB", n / (K * K * K), n % (K * K * K) * 10 / (K * K * K))
    } else if n >= K * K {
        sfmt!(*buf, "{} MiB", n / (K * K))
    } else if n >= K {
        sfmt!(*buf, "{} KiB", n / K)
    } else {
        sfmt!(*buf, "{} B", n)
    }
}

fn page_cpu(s: &mut Screen) {
    title(s, "İşlemci", "CPUID bilgileri");
    let info = cpu_info();
    let mut y = BODY_Y;
    let mut b = [0u8; 64];
    kv(s, y, "Model", info.brand());
    y += LINE_H;
    kv(s, y, "Üretici", info.vendor());
    y += LINE_H;
    kv(s, y, "Aile / model / adım", sfmt!(b, "{} / {} / {}", info.family, info.model, info.stepping));
    y += LINE_H;
    let mut b2 = [0u8; 32];
    kv(s, y, "Mantıksal çekirdek", sfmt!(b2, "{}", info.logical));
    y += LINE_H;
    let mut b3 = [0u8; 32];
    let mhz = time::tsc_per_ms() / 1000;
    kv(s, y, "TSC saat hızı", sfmt!(b3, "{} MHz", mhz));
    y += LINE_H + 16;

    s.text("Özellikler", PAD_X, y, Weight::Bold, Size::Size16, DIM);
    y += LINE_H + 4;
    let mut x = PAD_X;
    for (name, on) in info.features() {
        let w = Screen::text_width(name, Weight::Regular, Size::Size16) + 20;
        if x + w > s.width() - PAD_X {
            x = PAD_X;
            y += 34;
        }
        let (bg, fg) = if on { (0x0F3D1E, OK) } else { (SURFACE, FAINT) };
        s.round_rect(x, y - 4, w, 26, 13, bg, BG);
        s.text_on(name, x + 10, y, Weight::Regular, Size::Size16, fg, bg);
        x += w + 10;
    }
}

fn page_colors(s: &mut Screen) {
    title(s, "Ekran testi", "Renk paleti, gri tonlar ve gradyanlar");
    let w = s.width() - 2 * PAD_X;
    let mut y = BODY_Y;
    let sw: [u32; 8] = [0xFF3B30, 0xFF9F0A, 0xFFD60A, 0x30D158, 0x64D2FF, 0x0A84FF, 0xBF5AF2, 0xFF375F];
    let cw = (w - 7 * 12) / 8;
    for (i, c) in sw.iter().enumerate() {
        s.round_rect(PAD_X + i * (cw + 12), y, cw, 64, 12, *c, BG);
    }
    y += 96;
    for (row, mask) in [(0, 0xFFFFFFu32), (1, 0xFF0000), (2, 0x00FF00), (3, 0x0000FF)] {
        let yy = y + row * 44;
        for x in 0..w {
            let v = (x * 255 / (w - 1)) as u32;
            let c = (v << 16 | v << 8 | v) & mask;
            s.fill(PAD_X + x, yy, 1, 32, c);
        }
    }
    y += 4 * 44 + 12;
    let mut b = [0u8; 64];
    let (sw_, sh) = (s.width(), s.height());
    s.text(sfmt!(b, "Çözünürlük {} × {}", sw_, sh), PAD_X, y, Weight::Regular, Size::Size16, DIM);
}

fn page_keys(s: &mut Screen) {
    title(s, "Klavye testi", "Bir tuşa basın");
    s.centered("Bir tuşa basın", s.height() * 45 / 100, Weight::Regular, Size::Size16, DIM);
}

fn key_test(k: Key) {
    console::with(|s| {
        let y = s.height() * 40 / 100;
        let w = s.width();
        s.fill(0, y - 20, w, 120, BG);
        let mut b = [0u8; 48];
        let name = match k {
            Key::F(n) => sfmt!(b, "F{}", n),
            Key::Digit(d) => sfmt!(b, "{}", d),
            Key::Char(' ') => "Boşluk",
            Key::Char(c) => sfmt!(b, "{}", c),
            Key::Backspace => "Geri sil",
            Key::Up => "Yukarı",
            Key::Down => "Aşağı",
            Key::Enter => "Enter",
            Key::Esc => "Esc",
            Key::Other(sc) => sfmt!(b, "0x{:02X}", sc),
        };
        s.centered(name, y, Weight::Bold, Size::Size32, FG);
        let mut b2 = [0u8; 48];
        let code = match k {
            Key::Other(sc) => sfmt!(b2, "tarama kodu 0x{:02X}", sc),
            _ => sfmt!(b2, "tanınan tuş"),
        };
        s.centered(code, y + 52, Weight::Regular, Size::Size16, DIM);
    });
}

fn page_system(s: &mut Screen) {
    title(s, "Sistem", "AngoraOS hakkında");
    let mut y = BODY_Y;
    let mut b = [0u8; 64];
    kv(s, y, "Sürüm", sfmt!(b, "{} v{}", crate::KERNEL_NAME, crate::KERNEL_VERSION));
    y += LINE_H;
    let mut b1 = [0u8; 64];
    let boot = crate::BOOTLOADER_INFO
        .response()
        .map(|i| sfmt!(b1, "{} {}", i.name(), i.version()))
        .unwrap_or("bilinmiyor");
    kv(s, y, "Önyükleyici", boot);
    y += LINE_H;
    let info = cpu_info();
    kv(s, y, "İşlemci", info.brand());
    y += LINE_H;
    let mut b2 = [0u8; 48];
    let usable: u64 = crate::MEMMAP
        .response()
        .map(|m| {
            m.entries()
                .iter()
                .filter(|e| e.type_ == limine::memmap::MEMMAP_USABLE)
                .map(|e| e.length)
                .sum()
        })
        .unwrap_or(0);
    kv(s, y, "Bellek", sfmt!(b2, "{} MiB kullanılabilir", usable / (1024 * 1024)));
    y += LINE_H;
    let mut b3 = [0u8; 48];
    let (w, h) = (s.width(), s.height());
    kv(s, y, "Ekran", sfmt!(b3, "{} × {}", w, h));
    y += LINE_H;
    kv(s, y, "Kullanıcı", user_name());
    uptime_line(s);
}

fn uptime_line(s: &mut Screen) {
    let y = BODY_Y + 6 * LINE_H;
    let w = s.width();
    s.fill(PAD_X + KEY_COL, y, w - PAD_X - KEY_COL, LINE_H, BG);
    let t = time::uptime_ms() / 1000;
    let mut b = [0u8; 48];
    kv(s, y, "Çalışma süresi", sfmt!(b, "{:02}:{:02}:{:02}", t / 3600, t / 60 % 60, t % 60));
}

fn reboot() -> ! {
    console::with(|s| {
        s.clear();
        s.draw_logo();
        let y = s.logo_bottom() + 48;
        s.centered("Yeniden başlatılıyor...", y, Weight::Regular, Size::Size16, DIM);
    });
    time::sleep_ms(600);
    keyboard::reboot();
}

// ── CPUID ────────────────────────────────────────────────────

struct CpuInfo {
    vendor: [u8; 12],
    brand: [u8; 48],
    family: u32,
    model: u32,
    stepping: u32,
    logical: u32,
    ecx1: u32,
    edx1: u32,
    ebx7: u32,
    ecx_ext: u32,
}

impl CpuInfo {
    fn vendor(&self) -> &str {
        core::str::from_utf8(&self.vendor).unwrap_or("?")
    }

    fn brand(&self) -> &str {
        let end = self.brand.iter().position(|&c| c == 0).unwrap_or(48);
        core::str::from_utf8(&self.brand[..end]).unwrap_or("?").trim()
    }

    fn features(&self) -> [(&'static str, bool); 12] {
        let b = |r: u32, n: u32| r & (1 << n) != 0;
        [
            ("SSE2", b(self.edx1, 26)),
            ("SSE4.2", b(self.ecx1, 20)),
            ("AVX", b(self.ecx1, 28)),
            ("AVX2", b(self.ebx7, 5)),
            ("AVX-512", b(self.ebx7, 16)),
            ("AES-NI", b(self.ecx1, 25)),
            ("RDRAND", b(self.ecx1, 30)),
            ("SHA", b(self.ebx7, 29)),
            ("VT-x", b(self.ecx1, 5)),
            ("AMD-V", b(self.ecx_ext, 2)),
            ("x2APIC", b(self.ecx1, 21)),
            ("Hipervizör", b(self.ecx1, 31)),
        ]
    }
}

#[allow(unused_unsafe)]
fn cpu_info() -> CpuInfo {
    use core::arch::x86_64::__cpuid;
    let mut ci = CpuInfo {
        vendor: [0; 12],
        brand: [0; 48],
        family: 0,
        model: 0,
        stepping: 0,
        logical: 0,
        ecx1: 0,
        edx1: 0,
        ebx7: 0,
        ecx_ext: 0,
    };
    unsafe {
        let l0 = __cpuid(0);
        ci.vendor[0..4].copy_from_slice(&l0.ebx.to_le_bytes());
        ci.vendor[4..8].copy_from_slice(&l0.edx.to_le_bytes());
        ci.vendor[8..12].copy_from_slice(&l0.ecx.to_le_bytes());

        let l1 = __cpuid(1);
        let base_fam = (l1.eax >> 8) & 0xF;
        let base_model = (l1.eax >> 4) & 0xF;
        ci.stepping = l1.eax & 0xF;
        ci.family = if base_fam == 0xF { base_fam + ((l1.eax >> 20) & 0xFF) } else { base_fam };
        ci.model = if base_fam == 0x6 || base_fam == 0xF {
            base_model | (((l1.eax >> 16) & 0xF) << 4)
        } else {
            base_model
        };
        ci.logical = (l1.ebx >> 16) & 0xFF;
        ci.ecx1 = l1.ecx;
        ci.edx1 = l1.edx;
        if l0.eax >= 7 {
            ci.ebx7 = __cpuid(7).ebx;
        }

        let ext = __cpuid(0x8000_0000).eax;
        if ext >= 0x8000_0001 {
            ci.ecx_ext = __cpuid(0x8000_0001).ecx;
        }
        if ext >= 0x8000_0004 {
            for (i, leaf) in (0x8000_0002u32..=0x8000_0004).enumerate() {
                let r = __cpuid(leaf);
                for (j, reg) in [r.eax, r.ebx, r.ecx, r.edx].iter().enumerate() {
                    let o = i * 16 + j * 4;
                    ci.brand[o..o + 4].copy_from_slice(&reg.to_le_bytes());
                }
            }
        }
    }
    // Model adındaki art arda boşlukları teke indir ("CPU        E5645" → "CPU E5645").
    let mut out = [0u8; 48];
    let (mut n, mut prev_space) = (0, true);
    for &c in ci.brand.iter().take_while(|&&c| c != 0) {
        let space = c == b' ';
        if !(space && prev_space) {
            out[n] = c;
            n += 1;
        }
        prev_space = space;
    }
    ci.brand = out;
    ci
}
