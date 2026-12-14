//! Global Descriptor Table ve Task State Segment.

use spin::LazyLock;
use x86_64::VirtAddr;
use x86_64::instructions::segmentation::{CS, DS, ES, SS, Segment};
use x86_64::instructions::tables::load_tss;
use x86_64::structures::gdt::{Descriptor, GlobalDescriptorTable, SegmentSelector};
use x86_64::structures::tss::TaskStateSegment;

/// Çift hata (double fault) kendi yığınında çalışır; yığın taşmasında bile yakalanır.
pub const DOUBLE_FAULT_IST: u16 = 0;
const IST_STACK_SIZE: usize = 5 * 4096;

static TSS: LazyLock<TaskStateSegment> = LazyLock::new(|| {
    static mut DF_STACK: [u8; IST_STACK_SIZE] = [0; IST_STACK_SIZE];
    let mut tss = TaskStateSegment::new();
    let start = VirtAddr::from_ptr(&raw const DF_STACK);
    tss.interrupt_stack_table[DOUBLE_FAULT_IST as usize] = start + IST_STACK_SIZE as u64;
    tss
});

struct Selectors {
    code: SegmentSelector,
    data: SegmentSelector,
    tss: SegmentSelector,
}

static GDT: LazyLock<(GlobalDescriptorTable, Selectors)> = LazyLock::new(|| {
    let mut gdt = GlobalDescriptorTable::new();
    let code = gdt.append(Descriptor::kernel_code_segment());
    let data = gdt.append(Descriptor::kernel_data_segment());
    let tss = gdt.append(Descriptor::tss_segment(&TSS));
    (gdt, Selectors { code, data, tss })
});

pub fn init() {
    let (gdt, sel) = &*GDT;
    gdt.load();
    unsafe {
        CS::set_reg(sel.code);
        DS::set_reg(sel.data);
        ES::set_reg(sel.data);
        SS::set_reg(sel.data);
        load_tss(sel.tss);
    }
}
