import QtQuick
import Angora

Kaydirma {
    Column {
        width: parent.width; spacing: 18
        Grup {
            Satir { simge: Tema.i.bilgi; simgeRenk: "#8E8E93"; baslik: "Hakkında"; ok: true; onTiklandi: p.git("hakkinda") }
            Satir { simge: Tema.i.guncelle; simgeRenk: "#8E8E93"; baslik: "Yazılım Güncelleme"; ok: true; onTiklandi: p.git("guncelleme") }
            Satir { simge: Tema.i.disk; simgeRenk: "#8E8E93"; baslik: "Depolama"; ok: true; cizgi: false; onTiklandi: p.git("depolama") }
        }
        Grup {
            Satir { simge: Tema.i.saat; simgeRenk: "#0A84FF"; baslik: "Tarih ve Saat"; ok: true; onTiklandi: p.git("saat") }
            Satir { simge: Tema.i.dil; simgeRenk: "#0A84FF"; baslik: "Dil ve Bölge"; ok: true; cizgi: false; onTiklandi: p.git("dil") }
        }
        Grup {
            Satir { simge: Tema.i.paylas; simgeRenk: "#0A84FF"; baslik: "NitroDrop"; aciklama: "Yakınlardaki aygıtlarla dosya ve bağlantı paylaşımı"; ok: true; onTiklandi: p.git("nitrodrop") }
            Satir { simge: Tema.i.uygulama; simgeRenk: "#FF9F0A"; baslik: "Varsayılan Uygulamalar"; aciklama: "Tarayıcı, e‑posta, müzik, fotoğraf…"; ok: true; onTiklandi: p.git("varsayilan") }
            Satir { simge: Tema.i.guc; simgeRenk: "#30D158"; baslik: "Başlangıç Öğeleri"; aciklama: "Oturum açınca başlayan uygulamalar"; ok: true; cizgi: false; onTiklandi: p.git("baslangic") }
        }
        Grup {
            Satir { simge: Tema.i.yenidenBaslat; simgeRenk: "#8E8E93"; baslik: "Aktar veya Sıfırla"; ok: true; onTiklandi: p.git("sifirla") }
            Satir { simge: Tema.i.bilgi; simgeRenk: "#8E8E93"; baslik: "Yardım ve Kısayollar"; ok: true; cizgi: false; onTiklandi: p.git("yardim") }
        }
        // Tablet: ekran klavyesi ve alt gezinti (iPadOS Genel > Klavye gibi)
        Grup {
            visible: Sistem.durum.mobil === true
            Satir { simge: Tema.i.klavye; simgeRenk: "#8E8E93"; baslik: "Klavye"; aciklama: "Klavyeler, görünüm, tuş sesi, fiziksel klavye"; ok: true; onTiklandi: p.git("klavye") }
            Satir { simge: Tema.i.tablet; simgeRenk: "#0A84FF"; baslik: "Gezinti"; aciklama: "Hareketler ya da Geri, Ana Ekran, Son Uygulamalar düğmeleri"; ok: true; cizgi: false; onTiklandi: p.git("gezinti") }
        }
        // Mobil: ilk açılıştaki Hoş Geldiniz yardımcısını yeniden açar (kabuk tam ekran gösterir)
        Grup {
            visible: Sistem.durum.mobil === true
            Satir { simge: 0xF1821; simgeRenk: "#FF375F"; baslik: "Hoş Geldiniz Ekranı"; aciklama: "Dil, Wi‑Fi, ad, kilit kodu, görünüm ve duvar kâğıdı adımlarını yeniden gösterir"
                    ok: true; cizgi: false; onTiklandi: Sistem.kabugaIstek("hosgeldiniz") }
        }
    }
}
