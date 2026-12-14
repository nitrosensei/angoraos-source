//! PS/2 klavye (i8042), yoklama ile. Kesmeler gelince IRQ1'e taşınacak.
//! Tarama kodu seti 1 (denetleyici çevirisi açık, BIOS/UEFI varsayılanı).
//! Harf düzeni şimdilik ABD Q; Türkçe Q düzeni klavye ayarlarıyla gelecek.

use x86_64::instructions::port::Port;

#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub enum Key {
    F(u8),
    Esc,
    Digit(u8),
    Char(char),
    Backspace,
    Up,
    Down,
    Enter,
    Other(u8),
}

static mut EXTENDED: bool = false;
static mut SHIFT: bool = false;

const ROW_Q: &[u8] = b"qwertyuiop";
const ROW_A: &[u8] = b"asdfghjkl";
const ROW_Z: &[u8] = b"zxcvbnm";

/// Bekleyen bir tuş basışı varsa döndürür (bırakmaları yok sayar).
pub fn poll() -> Option<Key> {
    let mut status: Port<u8> = Port::new(0x64);
    let mut data: Port<u8> = Port::new(0x60);
    unsafe {
        let s = status.read();
        if s & 0x01 == 0 || s & 0x20 != 0 {
            return None; // veri yok ya da fare verisi
        }
        let sc = data.read();
        if sc == 0xE0 {
            EXTENDED = true;
            return None;
        }
        let ext = core::mem::replace(&mut *(&raw mut EXTENDED), false);
        let released = sc & 0x80 != 0;
        let code = sc & 0x7F;
        if !ext && (code == 0x2A || code == 0x36) {
            SHIFT = !released;
            return None;
        }
        if released {
            return None;
        }
        let shift = SHIFT;
        let letter = |row: &[u8], base: u8| {
            let c = row[(sc - base) as usize] as char;
            Key::Char(if shift { c.to_ascii_uppercase() } else { c })
        };
        Some(match (ext, sc) {
            (true, 0x48) => Key::Up,
            (true, 0x50) => Key::Down,
            (_, 0x1C) => Key::Enter,
            (false, 0x01) => Key::Esc,
            (false, 0x0E) => Key::Backspace,
            (false, 0x39) => Key::Char(' '),
            (false, 0x3B..=0x44) => Key::F(sc - 0x3A),
            (false, 0x57) => Key::F(11),
            (false, 0x58) => Key::F(12),
            (false, 0x02..=0x0A) => Key::Digit(sc - 0x01),
            (false, 0x0B) => Key::Digit(0),
            (false, 0x10..=0x19) => letter(ROW_Q, 0x10),
            (false, 0x1E..=0x26) => letter(ROW_A, 0x1E),
            (false, 0x2C..=0x32) => letter(ROW_Z, 0x2C),
            _ => Key::Other(sc),
        })
    }
}

/// Klavye denetleyicisi üzerinden sistemi yeniden başlatır.
pub fn reboot() -> ! {
    let mut status: Port<u8> = Port::new(0x64);
    unsafe {
        for _ in 0..100_000 {
            if status.read() & 0x02 == 0 {
                break;
            }
        }
        status.write(0xFE);
    }
    // Olmazsa: boş IDT + istisna → üçlü hata → yeniden başlatma.
    unsafe {
        let null = x86_64::structures::DescriptorTablePointer {
            limit: 0,
            base: x86_64::VirtAddr::new(0),
        };
        x86_64::instructions::tables::lidt(&null);
        core::arch::asm!("int3", options(noreturn));
    }
}
