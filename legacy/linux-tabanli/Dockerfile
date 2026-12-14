# AngoraOS Build Ortamı
# Bu Dockerfile, AngoraOS imajlarını derlemek için gerekli tüm araçları içerir.
# Kullanım: docker build -t angoraos-builder .

FROM debian:bookworm-slim

ARG DEBIAN_FRONTEND=noninteractive

RUN apt-get update && apt-get install -y --no-install-recommends \
    # Temel build araçları
    build-essential \
    gcc \
    g++ \
    make \
    bc \
    bison \
    flex \
    libssl-dev \
    libelf-dev \
    libncurses-dev \
    cpio \
    wget \
    curl \
    git \
    xz-utils \
    unzip \
    rsync \
    # Rootfs oluşturma
    debootstrap \
    squashfs-tools \
    dosfstools \
    parted \
    # QEMU test
    qemu-system-x86 \
    # Kernel build için ek
    python3 \
    python3-pip \
    kmod \
    cpio \
    && rm -rf /var/lib/apt/lists/*

WORKDIR /build

COPY . /build/angoraos

WORKDIR /build/angoraos

CMD ["bash", "scripts/build-all.sh"]
