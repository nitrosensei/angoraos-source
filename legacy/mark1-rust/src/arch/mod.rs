//! Mimariye özgü kod. Şimdilik sadece x86_64; ARM64 (mobil) sonra gelecek.

pub mod x86_64;

pub use self::x86_64::{halt_loop, init};
