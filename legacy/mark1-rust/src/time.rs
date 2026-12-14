//! Zaman: TSC (işlemci zaman sayacı), PIT ile kalibre edilir.
//! Kesme gerektirmez; açılış animasyonu ve çalışma süresi için yeterli.

use core::sync::atomic::{AtomicU64, Ordering};
use x86_64::instructions::port::Port;

static TSC_PER_MS: AtomicU64 = AtomicU64::new(2_000_000); // kalibrasyon başarısızsa ~2 GHz varsay
static BOOT_TSC: AtomicU64 = AtomicU64::new(0);

#[allow(unused_unsafe)]
pub fn rdtsc() -> u64 {
    unsafe { core::arch::x86_64::_rdtsc() }
}

/// PIT kanal 2'yi 10 ms'lik tek atışa kurup bu sürede TSC'nin kaç saydığını ölçer.
pub fn init() {
    BOOT_TSC.store(rdtsc(), Ordering::Relaxed);

    const MS: u64 = 10;
    const PIT_HZ: u64 = 1_193_182;
    let count = (PIT_HZ * MS / 1000) as u16;

    let mut ctrl: Port<u8> = Port::new(0x61);
    let mut cmd: Port<u8> = Port::new(0x43);
    let mut ch2: Port<u8> = Port::new(0x42);

    unsafe {
        let v = ctrl.read();
        ctrl.write((v & !0x02) | 0x01); // kapı açık, hoparlör kapalı
        cmd.write(0xB0); // kanal 2, düşük/yüksek bayt, mod 0
        ch2.write(count as u8);
        ch2.write((count >> 8) as u8);
        // Sayımı yeniden başlat: kapıyı kapatıp aç.
        let v = ctrl.read();
        ctrl.write(v & !0x01);
        ctrl.write(v | 0x01);

        let t0 = rdtsc();
        let mut guard = 0u64;
        while ctrl.read() & 0x20 == 0 {
            guard += 1;
            if guard > 50_000_000 {
                return; // PIT yok ya da yanıt vermiyor; varsayılan değer kalır
            }
        }
        let t1 = rdtsc();
        let per_ms = (t1 - t0) / MS;
        if per_ms > 100_000 {
            TSC_PER_MS.store(per_ms, Ordering::Relaxed);
        }
    }
}

pub fn tsc_per_ms() -> u64 {
    TSC_PER_MS.load(Ordering::Relaxed)
}

/// Açılıştan bu yana geçen milisaniye.
pub fn uptime_ms() -> u64 {
    (rdtsc() - BOOT_TSC.load(Ordering::Relaxed)) / tsc_per_ms()
}

pub fn sleep_ms(ms: u64) {
    let end = rdtsc() + ms * tsc_per_ms();
    while rdtsc() < end {
        core::hint::spin_loop();
    }
}
