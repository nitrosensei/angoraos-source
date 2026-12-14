//! AngoraOS-Mark1 — AngoraOS çekirdeği.
//!
//! Giriş noktası `kmain`. Limine önyükleyicisi bizi 64-bit long mode'da,
//! sayfalama açık ve kernel üst yarıya eşlenmiş halde başlatır.
//!
//! Açılış sessizdir: ekranda sadece logo ve ilerleme çubuğu görünür.
//! Loglar seri porta ve bellekteki günlüğe (F1) gider; komut satırında
//! `verbose` varsa ekrana da yazılır.

#![no_std]
#![no_main]
#![feature(abi_x86_interrupt)]

mod arch;
mod console;
mod keyboard;
mod log;
mod memory;
mod rtc;
mod serial;
mod time;
mod ui;

use limine::request::{
    BootloaderInfoRequest, ExecutableCmdlineRequest, FramebufferRequest, HhdmRequest,
    MemmapRequest,
};
use limine::{BaseRevision, RequestsEndMarker, RequestsStartMarker};

pub const KERNEL_NAME: &str = "AngoraOS-Mark1";
pub const KERNEL_VERSION: &str = env!("CARGO_PKG_VERSION");

// ── Limine istekleri ─────────────────────────────────────────

#[used]
#[unsafe(link_section = ".requests_start_marker")]
static REQUESTS_START: RequestsStartMarker = RequestsStartMarker::new();

#[used]
#[unsafe(link_section = ".requests")]
static BASE_REVISION: BaseRevision = BaseRevision::with_revision(3);

#[used]
#[unsafe(link_section = ".requests")]
pub(crate) static BOOTLOADER_INFO: BootloaderInfoRequest = BootloaderInfoRequest::new();

#[used]
#[unsafe(link_section = ".requests")]
pub(crate) static CMDLINE: ExecutableCmdlineRequest = ExecutableCmdlineRequest::new();

#[used]
#[unsafe(link_section = ".requests")]
static FRAMEBUFFER: FramebufferRequest = FramebufferRequest::new();

#[used]
#[unsafe(link_section = ".requests")]
static HHDM: HhdmRequest = HhdmRequest::new();

#[used]
#[unsafe(link_section = ".requests")]
pub(crate) static MEMMAP: MemmapRequest = MemmapRequest::new();

#[used]
#[unsafe(link_section = ".requests_end_marker")]
static REQUESTS_END: RequestsEndMarker = RequestsEndMarker::new();

// ── Giriş noktası ────────────────────────────────────────────

#[unsafe(no_mangle)]
extern "C" fn kmain() -> ! {
    serial::init();
    time::init();

    if !BASE_REVISION.is_supported() {
        serial_println!("[!!] Limine temel revizyonu desteklenmiyor");
        arch::halt_loop();
    }

    let cmdline = CMDLINE.response().map(|r| r.cmdline()).unwrap_or("");
    let verbose = cmdline.split_whitespace().any(|a| a == "verbose");

    if let Some(fb) = FRAMEBUFFER.response().and_then(|r| r.framebuffers().first().copied()) {
        console::init(fb, verbose);
        ui::boot_hints();
    }

    kprintln!("{} v{} başlatılıyor", KERNEL_NAME, KERNEL_VERSION);
    if let Some(info) = BOOTLOADER_INFO.response() {
        kprintln!("  önyükleyici : {} {}", info.name(), info.version());
    }
    kprintln!("  komut satırı: \"{}\"", cmdline);
    kprintln!("  [ok] TSC kalibre edildi: {} MHz", time::tsc_per_ms() / 1000);
    console::progress(15);

    arch::init();
    kprintln!("  [ok] GDT + TSS + IDT yüklendi");
    console::progress(40);

    let hhdm = HHDM.response().map(|r| r.offset).unwrap_or(0);
    kprintln!("  [ok] HHDM ofseti: {:#x}", hhdm);

    match MEMMAP.response() {
        Some(map) => memory::report(map.entries()),
        None => kprintln!("  [!!] bellek haritası alınamadı"),
    }
    console::progress(70);

    if cmdline.split_whitespace().any(|a| a == "panic-test") {
        panic!("panic-test parametresiyle bilerek tetiklendi");
    }

    // Kesme altyapısını sına: breakpoint yakalanıp geri dönmeli.
    x86_64::instructions::interrupts::int3();
    kprintln!("  [ok] kesme işleyicileri çalışıyor");
    console::progress(100);

    kprintln!("  [ok] klavye hazır (PS/2)");
    kprintln!("{} hazır. ({} ms)", KERNEL_NAME, time::uptime_ms());

    // Açılış bitti: kısayollar kalkar, logo kalır; sonra giriş ekranı.
    ui::start();

    // Kesmeler henüz açık değil: klavyeyi yoklayarak bekle.
    loop {
        if let Some(k) = keyboard::poll() {
            ui::key(k);
        }
        ui::tick();
        time::sleep_ms(5);
    }
}

#[panic_handler]
fn panic(info: &core::panic::PanicInfo) -> ! {
    x86_64::instructions::interrupts::disable();
    serial_println!("\n[PANIC] {}", info);
    console::panic_screen(info);
    arch::halt_loop();
}
