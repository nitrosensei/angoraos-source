# AngoraOS Ana Makefile (macOS + Linux uyumlu)
# Kullanım:
#   make setup        — Toolchain kontrolü (macOS: Homebrew + Docker)
#   make setup-macos  — macOS kurulum betiğini çalıştır
#   make build        — Tüm imajları derle
#   make build-docker — Docker ile derle
#   make run-desktop  — Desktop imajını QEMU'da başlat
#   make run-server   — Server imajını QEMU'da başlat
#   make clean        — Build çıktılarını temizle

SHELL := /bin/bash
REPO_ROOT := $(shell pwd)
BUILD_DIR := $(REPO_ROOT)/build-output
VERSION := 0.1

# Platform tespiti
UNAME_S := $(shell uname -s)

.PHONY: help setup setup-macos build build-docker rootfs-desktop rootfs-server kernel images run-desktop run-desktop-efi run-server clean clean-all

help: ## Yardım
	@echo ""
	@echo "  AngoraOS Makefile"
	@echo "  ─────────────────"
	@echo "  Platform: $(UNAME_S)"
	@echo ""
	@grep -E '^[a-zA-Z_-]+:.*?## .*$$' $(MAKEFILE_LIST) | awk 'BEGIN {FS = ":.*?## "}; {printf "  \033[36m%-20s\033[0m %s\n", $$1, $$2}'
	@echo ""

setup: ## Toolchain kontrolü
	bash scripts/setup-toolchain.sh

setup-macos: ## macOS kurulum (Homebrew + Docker + Araçlar)
	bash scripts/setup-macos.sh

build: ## Tüm imajları derle (Linux veya macOS)
	bash scripts/build-all.sh

build-docker: ## Docker ile derle (her platformda çalışır)
	docker build -t angoraos-builder .
	docker run --rm -v $(BUILD_DIR):/build/output angoraos-builder

rootfs-desktop: ## Desktop kök dosya sistemi oluştur
	bash scripts/build-rootfs.sh desktop $(BUILD_DIR)/rootfs

rootfs-server: ## Server kök dosya sistemi oluştur
	bash scripts/build-rootfs.sh server $(BUILD_DIR)/rootfs-server

kernel: ## Kernel çek ve derle
	bash scripts/fetch-kernel.sh
	bash scripts/build-kernel.sh

images: ## Boot imajlarını oluştur
	bash scripts/create-boot-image.sh

run-desktop: ## Desktop imajını QEMU'da başlat (BIOS)
	bash scripts/run-qemu.sh desktop bios

run-desktop-efi: ## Desktop imajını QEMU'da başlat (EFI)
	bash scripts/run-qemu.sh desktop efi

run-server: ## Server imajını QEMU'da başlat (BIOS)
	bash scripts/run-qemu.sh server bios

clean: ## Build çıktılarını temizle
	@echo "Temizleniyor: $(BUILD_DIR)"
	rm -rf $(BUILD_DIR)
	@echo "Temizlendi."

clean-all: ## Her şeyi temizle (Docker image dahil)
	@echo "Temizleniyor: $(BUILD_DIR)"
	rm -rf $(BUILD_DIR)
	@echo "Docker image temizleniyor..."
	docker rmi angoraos-builder 2>/dev/null || true
	@echo "Temizlendi."
