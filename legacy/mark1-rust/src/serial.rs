//! COM1 seri port (16550 UART). Erken log ve QEMU/Proxmox testleri için.

use core::fmt::{self, Write};
use spin::Mutex;
use x86_64::instructions::port::Port;

const COM1: u16 = 0x3F8;

pub struct Serial {
    base: u16,
}

impl Serial {
    const fn new(base: u16) -> Self {
        Self { base }
    }

    fn port(&self, off: u16) -> Port<u8> {
        Port::new(self.base + off)
    }

    fn init(&mut self) {
        unsafe {
            self.port(1).write(0x00); // kesmeler kapalı
            self.port(3).write(0x80); // DLAB aç
            self.port(0).write(0x01); // bölen 1 → 115200 baud
            self.port(1).write(0x00);
            self.port(3).write(0x03); // 8N1
            self.port(2).write(0xC7); // FIFO aç, temizle
            self.port(4).write(0x0B); // DTR + RTS + OUT2
        }
    }

    fn send(&mut self, b: u8) {
        unsafe {
            let mut lsr = self.port(5);
            while lsr.read() & 0x20 == 0 {
                core::hint::spin_loop();
            }
            self.port(0).write(b);
        }
    }
}

impl Write for Serial {
    fn write_str(&mut self, s: &str) -> fmt::Result {
        for b in s.bytes() {
            if b == b'\n' {
                self.send(b'\r');
            }
            self.send(b);
        }
        Ok(())
    }
}

pub static SERIAL: Mutex<Serial> = Mutex::new(Serial::new(COM1));

pub fn init() {
    SERIAL.lock().init();
}

#[doc(hidden)]
pub fn _print(args: fmt::Arguments) {
    x86_64::instructions::interrupts::without_interrupts(|| {
        let _ = SERIAL.lock().write_fmt(args);
    });
}

/// Sadece seri porta yazar.
#[macro_export]
macro_rules! serial_println {
    () => { $crate::serial::_print(format_args!("\n")) };
    ($($arg:tt)*) => {
        $crate::serial::_print(format_args!("{}\n", format_args!($($arg)*)))
    };
}

/// Seri porta, bellekteki günlüğe (F1) ve ayrıntılı moddaysa ekrana yazar.
#[macro_export]
macro_rules! kprintln {
    ($($arg:tt)*) => {{
        $crate::serial_println!($($arg)*);
        $crate::log::_print(format_args!("{}\n", format_args!($($arg)*)));
        $crate::console::_print(format_args!("{}\n", format_args!($($arg)*)));
    }};
}
