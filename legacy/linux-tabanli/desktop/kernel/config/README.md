# AngoraOS Kernel Yapılandırma

## Yapılandırma dosyaları

| Dosya | Amaç |
|-------|------|
| `defconfig-angoraos` | AngoraOS Desktop için temel kernel yapılandırması (x86_64) |
| `defconfig-angoraos-server` | AngoraOS Server için minimal yapılandırma (henüz yok) |

## Kernel derleme adımları

```bash
# 1. Linux kernel kaynağını çek
cd /opt
git clone --depth 1 --branch v6.12 https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git linux-angoraos
cd linux-angoraos

# 2. AngoraOS defconfig'ini uygula
make ARCH=x86_64 O=./build defconfig
cp /path/to/angoraos/desktop/kernel/config/defconfig-angoraos ./build/.config
make ARCH=x86_64 O=./build olddefconfig

# 3. LOCALVERSION ile derle
make -j"$(nproc)" ARCH=x86_64 O=./build LOCALVERSION=-angoraos

# 4. Modülleri rootfs'e kopyala
sudo make modules_install ARCH=x86_64 O=./build INSTALL_MOD_PATH=/path/to/rootfs
```

## LOCALVERSION

Tüm AngoraOS kernel derlemelerinde `LOCALVERSION=-angoraos` kullanılır.
Bu, `uname -r` çıktısını `6.12.x-angoraos` şeklinde yapar — böylece kullanıcının çalıştırma çekirdeğinin AngoraOS'a ait olduğu anlaşılır.

## Patch'ler

`../patches/` dizininde AngoraOS'a özgü kernel değişiklikleri tutulur.
Patch'ler `git format-patch` formatında olmalıdır ve her biri tek bir mantıksal değişikliği temsil etmelidir.
