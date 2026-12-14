//! Kernel günlüğü: tüm kprintln çıktısı bellekte tutulur (F1 ekranı için).

use spin::Mutex;

const CAP: usize = 32 * 1024;

pub struct LogBuf {
    buf: [u8; CAP],
    len: usize,
}

static LOG: Mutex<LogBuf> = Mutex::new(LogBuf { buf: [0; CAP], len: 0 });

impl core::fmt::Write for LogBuf {
    fn write_str(&mut self, s: &str) -> core::fmt::Result {
        let b = s.as_bytes();
        if self.len + b.len() > CAP {
            // En eski yarıyı at (satır başından kesmek için ilk '\n'e kadar).
            let half = CAP / 2;
            let cut = self.buf[half..self.len]
                .iter()
                .position(|&c| c == b'\n')
                .map(|p| half + p + 1)
                .unwrap_or(half);
            self.buf.copy_within(cut..self.len, 0);
            self.len -= cut;
        }
        let n = b.len().min(CAP - self.len);
        self.buf[self.len..self.len + n].copy_from_slice(&b[..n]);
        self.len += n;
        Ok(())
    }
}

#[doc(hidden)]
pub fn _print(args: core::fmt::Arguments) {
    use core::fmt::Write;
    x86_64::instructions::interrupts::without_interrupts(|| {
        let _ = LOG.lock().write_fmt(args);
    });
}

/// Son `max` satırı sırayla `f`'ye verir.
pub fn last_lines(max: usize, mut f: impl FnMut(&str)) {
    let log = LOG.lock();
    let text = core::str::from_utf8(&log.buf[..log.len]).unwrap_or("");
    let text = text.strip_suffix('\n').unwrap_or(text);
    let total = text.lines().count();
    for line in text.lines().skip(total.saturating_sub(max)) {
        f(line);
    }
}
