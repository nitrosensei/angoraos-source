//! CMOS gerçek zaman saati (RTC). Saat dilimi şimdilik sabit: Türkiye (UTC+3).

use x86_64::instructions::port::Port;

/// RTC UTC tutuyorsa yerel saate eklenecek fark (saat). Proxmox "other" türü VM'lerde RTC UTC'dir.
const TZ_OFFSET_H: i64 = 3;

#[derive(Clone, Copy)]
pub struct DateTime {
    pub year: i64,
    pub month: u32,
    pub day: u32,
    pub hour: u32,
    pub minute: u32,
    #[allow(dead_code)]
    pub second: u32,
}

fn read_reg(reg: u8) -> u8 {
    let mut idx: Port<u8> = Port::new(0x70);
    let mut data: Port<u8> = Port::new(0x71);
    unsafe {
        idx.write(reg | 0x80); // NMI kapalı kalsın
        data.read()
    }
}

fn updating() -> bool {
    read_reg(0x0A) & 0x80 != 0
}

fn raw() -> [u8; 6] {
    while updating() {
        core::hint::spin_loop();
    }
    [read_reg(0x00), read_reg(0x02), read_reg(0x04), read_reg(0x07), read_reg(0x08), read_reg(0x09)]
}

pub fn now() -> DateTime {
    // Güncelleme sırasında okumayı önlemek için iki okuma aynı olana kadar tekrarla.
    let mut a = raw();
    loop {
        let b = raw();
        if a == b {
            break;
        }
        a = b;
    }
    let status_b = read_reg(0x0B);
    let bcd = status_b & 0x04 == 0;
    let h24 = status_b & 0x02 != 0;
    let dec = |v: u8| if bcd { (v & 0x0F) + (v >> 4) * 10 } else { v };

    let second = dec(a[0]) as u32;
    let minute = dec(a[1]) as u32;
    let pm = a[2] & 0x80 != 0;
    let mut hour = dec(a[2] & 0x7F) as u32;
    if !h24 {
        hour %= 12;
        if pm {
            hour += 12;
        }
    }
    let day = dec(a[3]) as u32;
    let month = dec(a[4]) as u32;
    let year = 2000 + dec(a[5]) as i64;

    shift_hours(DateTime { year, month, day, hour, minute, second }, TZ_OFFSET_H)
}

fn days_in_month(y: i64, m: u32) -> u32 {
    match m {
        2 if (y % 4 == 0 && y % 100 != 0) || y % 400 == 0 => 29,
        2 => 28,
        4 | 6 | 9 | 11 => 30,
        _ => 31,
    }
}

fn shift_hours(mut t: DateTime, h: i64) -> DateTime {
    let mut hour = t.hour as i64 + h;
    while hour >= 24 {
        hour -= 24;
        t.day += 1;
        if t.day > days_in_month(t.year, t.month) {
            t.day = 1;
            t.month += 1;
            if t.month > 12 {
                t.month = 1;
                t.year += 1;
            }
        }
    }
    while hour < 0 {
        hour += 24;
        if t.day > 1 {
            t.day -= 1;
        } else {
            t.month = if t.month > 1 { t.month - 1 } else { 12 };
            if t.month == 12 {
                t.year -= 1;
            }
            t.day = days_in_month(t.year, t.month);
        }
    }
    t.hour = hour as u32;
    t
}

/// Haftanın günü, 0 = Pazar (Sakamoto yöntemi).
pub fn weekday(t: &DateTime) -> usize {
    const T: [i64; 12] = [0, 3, 2, 5, 0, 3, 5, 1, 4, 6, 2, 4];
    let y = if t.month < 3 { t.year - 1 } else { t.year };
    ((y + y / 4 - y / 100 + y / 400 + T[(t.month - 1) as usize] + t.day as i64) % 7) as usize
}

pub const DAYS_SHORT: [&str; 7] = ["Paz", "Pzt", "Sal", "Çar", "Per", "Cum", "Cmt"];
pub const MONTHS_SHORT: [&str; 12] =
    ["Oca", "Şub", "Mar", "Nis", "May", "Haz", "Tem", "Ağu", "Eyl", "Eki", "Kas", "Ara"];
