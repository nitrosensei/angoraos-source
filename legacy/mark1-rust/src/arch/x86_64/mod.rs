mod gdt;
mod idt;

pub fn init() {
    gdt::init();
    idt::init();
}

pub fn halt_loop() -> ! {
    loop {
        ::x86_64::instructions::hlt();
    }
}
