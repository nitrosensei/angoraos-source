//! Fiziksel bellek. Şimdilik: Limine bellek haritasını özetle.
//! Sonraki adım: çerçeve ayırıcı (frame allocator) ve sayfa tabloları.

use crate::kprintln;
use limine::memmap::{self, Entry};

pub fn report(entries: &[&Entry]) {
    let mut usable = 0u64;
    let mut reclaimable = 0u64;
    let mut total = 0u64;

    for e in entries {
        total += e.length;
        match e.type_ {
            memmap::MEMMAP_USABLE => usable += e.length,
            memmap::MEMMAP_BOOTLOADER_RECLAIMABLE | memmap::MEMMAP_ACPI_RECLAIMABLE => {
                reclaimable += e.length
            }
            _ => {}
        }
    }

    kprintln!(
        "  [ok] bellek: {} MiB kullanılabilir, {} MiB geri alınabilir ({} bölge)",
        usable / (1024 * 1024),
        reclaimable / (1024 * 1024),
        entries.len()
    );
    let _ = total;
}
