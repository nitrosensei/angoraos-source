# AngoraOS-Mark1 — derleme, ISO üretimi ve QEMU testi.
# Linux/WSL içinde çalışır (Windows'ta: wsl -d <dağıtım>).
#
#   make            — kernel'i derle
#   make iso        — önyüklenebilir ISO üret (BIOS + UEFI)
#   make run        — ISO'yu QEMU'da UEFI ile aç
#   make run-bios   — ISO'yu QEMU'da BIOS ile aç
#   make test       — başsız aç, seri log + ekran görüntüsü
#   VERBOSE=1       — açılışta loglar ekranda görünsün (örn. make run VERBOSE=1)
#   PANIC_TEST=1    — çökme ekranını denemek için kernel bilerek panikler

SHELL      := /bin/bash
OUT        ?= $(HOME)/angoraos-build
LIMINE_DIR ?= $(OUT)/limine
TARGET_DIR := $(OUT)/target
PROFILE    ?= release
CMDLINE    ?= $(if $(VERBOSE),verbose,)$(if $(PANIC_TEST), panic-test,)
KERNEL     := $(TARGET_DIR)/x86_64-unknown-none/$(PROFILE)/angoraos-mark1
ISO        := $(OUT)/angoraos-mark1.iso
OVMF       ?= /usr/share/OVMF/OVMF_CODE_4M.fd
OVMF_VARS  ?= /usr/share/OVMF/OVMF_VARS_4M.fd
UEFI_FLAGS  = -drive if=pflash,format=raw,readonly=on,file=$(OVMF) -drive if=pflash,format=raw,file=$(OUT)/ovmf-vars.fd
QEMU_FLAGS := -M q35 -m 2G -smp 2 -serial stdio -no-reboot

.PHONY: all kernel iso run run-bios test clean

all: kernel

kernel:
	CARGO_TARGET_DIR=$(TARGET_DIR) cargo build $(if $(filter release,$(PROFILE)),--release,)

$(LIMINE_DIR)/limine:
	[ -d $(LIMINE_DIR) ] || git clone -q https://codeberg.org/Limine/Limine.git --branch=v10.x-binary --depth=1 $(LIMINE_DIR)
	$(MAKE) -C $(LIMINE_DIR)

iso: kernel $(LIMINE_DIR)/limine
	rm -rf $(OUT)/iso_root
	mkdir -p $(OUT)/iso_root/boot/limine $(OUT)/iso_root/EFI/BOOT
	cp $(KERNEL) $(OUT)/iso_root/boot/angoraos-mark1
	sed "s|^    cmdline:.*|    cmdline: $(CMDLINE)|" limine.conf > $(OUT)/iso_root/boot/limine/limine.conf
	cp $(LIMINE_DIR)/limine-bios.sys $(LIMINE_DIR)/limine-bios-cd.bin \
	   $(LIMINE_DIR)/limine-uefi-cd.bin $(OUT)/iso_root/boot/limine/
	cp $(LIMINE_DIR)/BOOTX64.EFI $(LIMINE_DIR)/BOOTIA32.EFI $(OUT)/iso_root/EFI/BOOT/
	xorriso -as mkisofs -R -r -J -b boot/limine/limine-bios-cd.bin \
		-no-emul-boot -boot-load-size 4 -boot-info-table -hfsplus \
		-apm-block-size 2048 --efi-boot boot/limine/limine-uefi-cd.bin \
		-efi-boot-part --efi-boot-image --protective-msdos-label \
		$(OUT)/iso_root -o $(ISO) 2>/dev/null
	$(LIMINE_DIR)/limine bios-install $(ISO) 2>/dev/null
	@echo "ISO hazır: $(ISO)"

run: iso
	cp -n $(OVMF_VARS) $(OUT)/ovmf-vars.fd
	qemu-system-x86_64 $(QEMU_FLAGS) $(UEFI_FLAGS) -cdrom $(ISO)

run-bios: iso
	qemu-system-x86_64 $(QEMU_FLAGS) -cdrom $(ISO)

# Başsız test: seri çıktıyı $(OUT)/serial.log'a, ekranı $(OUT)/screen.png'ye yazar.
test: iso
	cp -n $(OVMF_VARS) $(OUT)/ovmf-vars.fd
	bash scripts/qemu-test.sh $(ISO) $(OUT) "$(UEFI_FLAGS)"

clean:
	rm -rf $(TARGET_DIR) $(OUT)/iso_root $(ISO)
