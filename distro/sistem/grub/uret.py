#!/usr/bin/env python3
"""GRUB teması görselleri ve theme*.txt dosyaları (çıktı bu klasöre yazılır, depoda durur).

uv run --with playwright==1.55.0 python distro/sistem/grub/uret.py <chromium headless_shell yolu>
GRUB menüsü yalnız dikey liste çizebilir; simgeler 128 px üretilir, GRUB küçültür.
theme.txt küçük, theme-buyuk.txt en az 1000 piksel yüksek ekranlar içindir (angora-menu.cfg seçer).
Yazı tipleri Latin + Kiril + noktalama ile sınırlıdır (tüm Inter açılışı yavaşlatır).
"""
import re, subprocess, sys
from pathlib import Path
from playwright.sync_api import sync_playwright

B = Path(__file__).parent
LOGO = (B / "../../../branding/logo/angoraos-logo-beyaz.svg").read_text()
KUTU = re.search(r'viewBox="([^"]+)"', LOGO)[1]
LOGO_IC = LOGO[LOGO.index(">", LOGO.index("<svg")) + 1:LOGO.rindex("</svg>")]


def logo(x, y, b):
    return f'<svg x="{x}" y="{y}" width="{b}" height="{b}" viewBox="{KUTU}">{LOGO_IC}</svg>'


C = 'fill="none" stroke="#fff" stroke-width="5" stroke-linecap="round" stroke-linejoin="round"'
SEKIL = {   # 128x128, disk gövdesinin üstüne
    "angoraos": logo(33, 24, 62),
    "windows": "".join(f'<rect x="{x}" y="{y}" width="21" height="21" rx="2" fill="#fff"/>' for x in (41, 66) for y in (31, 56)),
    "gnu-linux": f'<path {C} d="M44 40l16 15-16 15M68 72h18"/>',
    "recovery": f'<path {C} d="M42 46a25 25 0 1 1-3 19M40 32v15h15"/>',
    "advanced": f'<path {C} d="M64 30l27 14-27 14-27-14zM38 58l26 14 26-14"/>',
    "memtest": f'<rect {C} x="45" y="36" width="38" height="38" rx="6"/><path {C} d="M55 27v9M73 27v9M55 74v9M73 74v9M36 46h9M36 64h9M83 46h9M83 64h9"/>',
    "efi": f'<path {C} d="M40 42h28M84 42h4M40 68h6M62 68h26"/><circle {C} cx="76" cy="42" r="7"/><circle {C} cx="54" cy="68" r="7"/>',
    "os": f'<circle {C} cx="64" cy="55" r="20"/><circle cx="64" cy="55" r="4" fill="#fff"/>',
}


def disk(ic):
    return f'''<svg xmlns="http://www.w3.org/2000/svg" width="128" height="128" viewBox="0 0 128 128"><defs>
<linearGradient id="g" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#4a4a50"/><stop offset="1" stop-color="#26262a"/></linearGradient>
<linearGradient id="k" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#fff" stop-opacity=".38"/><stop offset="1" stop-color="#fff" stop-opacity=".07"/></linearGradient></defs>
<rect x="15" y="8" width="98" height="112" rx="17" fill="url(#g)"/><rect x="16" y="9" width="96" height="110" rx="16" fill="none" stroke="url(#k)" stroke-width="2"/>
<path d="M16 98h96" stroke="#000" stroke-opacity=".45" stroke-width="2"/><path d="M16 100h96" stroke="#fff" stroke-opacity=".08" stroke-width="2"/>
<circle cx="98" cy="109" r="3" fill="#8e8e93"/>{ic}</svg>'''


ZEMIN = '''<div style="width:1920px;height:1080px;background:#0a0a0c;position:relative;overflow:hidden">
<div style="position:absolute;inset:0;background:radial-gradient(1100px 640px at 50% 18%,#26262d,#121216 55%,#0a0a0c 100%)"></div></div>'''


def tema(k, son):
    p = lambda n: round(n * k)
    return f'''# AngoraOS açılış menüsü. uret.py yazar; elle değiştirmeyin.
title-text: ""
desktop-image: "zemin.png"
desktop-image-scale-method: "stretch"
desktop-color: "#0a0a0c"
terminal-font: "Unifont Regular 16"
terminal-left: "10%"
terminal-top: "10%"
terminal-width: "80%"
terminal-height: "80%"
terminal-border: "0"

+ image {{
  left = 50%-{p(48)}
  top = 9%
  width = {p(96)}
  height = {p(96)}
  file = "logo{son}.png"
}}

+ boot_menu {{
  left = 50%-{p(270)}
  top = 29%
  width = {p(540)}
  height = 56%
  item_font = "Inter Regular {p(20)}"
  selected_item_font = "Inter SemiBold Regular {p(20)}"
  item_color = "#a1a1a8"
  selected_item_color = "#ffffff"
  icon_width = {p(48)}
  icon_height = {p(48)}
  item_height = {p(48)}
  item_padding = {p(10)}
  item_icon_space = {p(16)}
  item_spacing = {p(10) * 2 + p(6)}
  item_pixmap_style = "bos{son}_*.png"
  selected_item_pixmap_style = "secim{son}_*.png"
  scrollbar = true
  scrollbar_width = {p(4)}
  scrollbar_thumb = "kaydir_*.png"
}}

+ progress_bar {{
  id = "__timeout__"
  left = 50%-{p(90)}
  top = 86%
  width = {p(180)}
  height = 28
  show_text = false
  bar_style = "cubuk_*.png"
  highlight_style = "dolu_*.png"
}}

+ label {{
  left = 0
  top = 100%-{p(56)}
  width = 100%
  height = {p(24)}
  align = "center"
  color = "#7c7c84"
  font = "Inter Regular {p(15)}"
  text = "Yukarı / Aşağı: seç     Enter: aç"
}}
'''


with sync_playwright() as pw:
    b = pw.chromium.launch(executable_path=sys.argv[1])
    s = b.new_page(viewport={"width": 1920, "height": 1080})

    def cek(html, w, h, yol, seffaf=True):
        s.set_content(f'<style>*{{margin:0}}svg{{display:block}}</style>{html}')
        s.screenshot(path=str(B / yol), clip={"x": 0, "y": 0, "width": w, "height": h}, omit_background=seffaf)

    (B / "icons").mkdir(exist_ok=True)
    for ad, ic in SEKIL.items():
        cek(disk(ic), 128, 128, f"icons/{ad}.png")
    cek(ZEMIN, 1920, 1080, "zemin.png", False)
    for son, k in (("", 1), ("-buyuk", 1.5)):
        n = round(96 * k)
        cek(f'<svg xmlns="http://www.w3.org/2000/svg" width="{n}" height="{n}">{logo(0, 0, n)}</svg>', n, n, f"logo{son}.png")
        # Seçim kutusu: dokuz parça (GRUB köşeleri korur, ortayı uzatır)
        r = round(10 * k)
        ku = f'<div style="box-sizing:border-box;width:{3*r}px;height:{3*r}px;border-radius:{r}px;background:rgba(255,255,255,.10);border:{k}px solid rgba(255,255,255,.16)"></div>'
        for y, sat in enumerate(("nw n ne", "w c e", "sw s se")):
            for x, ad in enumerate(sat.split()):
                s.set_content(f"<style>*{{margin:0}}</style>{ku}")
                s.screenshot(path=str(B / f"secim{son}_{ad}.png"), clip={"x": x * r, "y": y * r, "width": r, "height": r}, omit_background=True)
        # Seçilmeyen satır: aynı kenar payı, saydam (yoksa seçilen satır kayar, kutusu alttaki simgenin altında kalır)
        for ad in "nw n ne w c e sw s se".split():
            cek("", r, r, f"bos{son}_{ad}.png")
        (B / f"theme{son}.txt").write_text(tema(k, son))
    # Geri sayım: GRUB çubuğu 28 px'ten ince çizmez; ince çizgi 28 px'lik saydam görselin ortasındadır
    for ad, renk in (("cubuk", "rgba(255,255,255,.16)"), ("dolu", "#ffffff")):
        cek(f'<div style="width:8px;height:3px;margin-top:12px;position:absolute;background:{renk}"></div>', 8, 28, f"{ad}_c.png")
    cek('<div style="width:4px;height:4px;background:rgba(255,255,255,.35)"></div>', 4, 4, "kaydir_c.png")
    b.close()

INTER = "/usr/share/fonts/opentype/inter/"
for ad, dosya, boy in (("Inter", "Regular", 15), ("Inter", "Regular", 20), ("Inter SemiBold", "SemiBold", 20),
                        ("Inter", "Regular", 22), ("Inter", "Regular", 30), ("Inter SemiBold", "SemiBold", 30)):
    subprocess.run(["grub-mkfont", "-r", "0x20-0x52f,0x2010-0x2027", "-n", ad, "-s", str(boy), "-o",
                    str(B / f"inter-{dosya.lower()}-{boy}.pf2"), f"{INTER}Inter-{dosya}.otf"], check=True, stderr=subprocess.DEVNULL)
