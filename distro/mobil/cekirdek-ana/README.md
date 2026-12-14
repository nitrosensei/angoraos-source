# Mark10-ana — TB-X606F için ana hat çekirdek deneme hattı

Masaüstü Mark6 ile aynı **Linux 7.3.4** üzerinde Lenovo Tab M10 FHD Plus (TB-X606F, MT8768/MT6765).
Üretim tablet çekirdeği bu değil (o: `../cekirdek/`, 4.9.302 + halium). Ayrıntılı durum ve
bileşen tablosu: [`docs/mobil-ana-cekirdek.md`](../../../docs/mobil-ana-cekirdek.md).

| Dosya | Ne |
|---|---|
| `derle.sh` | kaynak → yamalar → ayar → derleme → `Image.gz-dtb`, `dt.img`, tanı initramfs, (isteğe bağlı) boot.img |
| `angora-mark10-mobil-ana.config` | arm64 defconfig üstüne parça (`LOCALVERSION=-angora-mark10-ana`) |
| `dts/mt8768-lenovo-achilles6-row-wifi.dts` | cihaz ağacı; her düğümde kaynak işareti ([V49] satıcı dts, [DWS] pin tablosu, [NOK] Nokia 3.1 Plus portu, [V] varsayım) |
| `yamalar/0001…0024` | adomerle/linux-mt6765 (Arseniy Velikanov) MT6765 yamaları, 7.3.4'e taşınmış |
| `yamalar/0100` | AngoraOS: `mtk-lk-fb` — LK'nın açık bıraktığı ekranı simple-framebuffer/simpledrm'e devreder |
| `tani/init` | tanı initramfs'i: ekranda özet, USB ağı (NCM+RNDIS), telnet, http; eMMC'ye yazmaz |

```sh
# derleme kapsayıcısı (root)
bash derle.sh                               # → /root/mobil/cekirdek-ana/cikti/
bash derle.sh /root/mobil/yedek/boot.img    # + angora-ana-boot.img (başlık/adresler özgünden; FLAŞLANMAZ)
ADIMLAR="derle cikti" bash derle.sh         # yalnız yeniden derle
MODULLER=1 bash derle.sh                    # modülleri de derle
```

Deneme (karar kullanıcının; flaşsız): `fastboot boot angora-ana-boot.img`. Bilgisayardan
`telnet 172.16.42.1` ya da `http://172.16.42.1/dmesg.txt`.
