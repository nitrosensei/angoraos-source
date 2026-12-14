import QtQuick
import Angora

Kaydirma {
    id: k
    readonly property var a: Sistem.ayarlar
    property var aygitlar: ({ cikislar: [], girisler: [] })
    property var uyarilar: []
    function yenile() { k.aygitlar = Sistem.sesAygitlari() }
    Component.onCompleted: { yenile(); k.uyarilar = Sistem.uyariSesleri() }
    Timer { interval: 4000; running: true; repeat: true; onTriggered: k.yenile() }
    // Aygıt takılıp çıkarılınca (USB kulaklık, mikrofon) liste beklemeden tazelenir
    readonly property string aygitImza: Sistem.durum.sesVar + "/" + Sistem.durum.mikrofonVar
    onAygitImzaChanged: k.yenile()

    Column {
        width: parent.width; spacing: 18
        // Çıkış aygıtı yoksa (yalnız mikrofon) Çıkış ve Ses Efektleri gizli; hiç ses aygıtı yoksa bölme listede yok
        Grup {
            baslik: "Çıkış"
            visible: Sistem.durum.sesVar === true
            Repeater {
                model: k.aygitlar.cikislar
                Satir { required property var modelData
                        simge: Tema.i.ses; baslik: modelData.ad; tiklanir: !modelData.varsayilan
                        onTiklandi: { Sistem.sesAygitiSec(modelData.id); k.yenile() }
                        Simge { visible: modelData.varsayilan; kod: Tema.i.tik; boyut: 16; color: Tema.vurgu } }
            }
            Satir { baslik: "Çıkış ses düzeyi"
                    Kaydirici { width: 260; solSimge: Tema.i.sesAz; sagSimge: Tema.i.ses; deger: Sistem.durum.ses / 100
                                onSurukleniyor: (d) => Sistem.sesAyarla(Math.round(d * 100)) } }
            Satir { baslik: "Sesi kapat"; cizgi: false
                    Anahtar { acik: Sistem.durum.sessiz === true; onDegisti: Sistem.sessizDegistir() } }
        }
        Grup {
            baslik: "Giriş"
            visible: k.aygitlar.girisler.length > 0
            Repeater {
                model: k.aygitlar.girisler
                Satir { required property var modelData
                        simge: Tema.i.mikrofon; baslik: modelData.ad; tiklanir: !modelData.varsayilan
                        onTiklandi: { Sistem.sesAygitiSec(modelData.id); k.yenile() }
                        Simge { visible: modelData.varsayilan; kod: Tema.i.tik; boyut: 16; color: Tema.vurgu } }
            }
            Satir { baslik: "Giriş ses düzeyi"; cizgi: false
                    Kaydirici { width: 260; solSimge: Tema.i.mikrofon; deger: (k.aygitlar.girisDuzey || 0) / 100
                                onBirakildi: (d) => Sistem.girisAyarla(Math.round(d * 100)) } }
        }
        // macOS "Ses Efektleri": sistem seslerinin kendi düzeyi ve hangi olayda çalacağı
        Grup {
            baslik: "Ses Efektleri"
            visible: Sistem.durum.sesVar === true
            Satir { baslik: "Uyarı sesi"
                    visible: k.uyarilar.length > 0
                    Secici { width: 200; secenekler: k.uyarilar.map(function (s) { return { ad: s.baslik, deger: s.ad } })
                             currentIndex: k.uyarilar.map(function (s) { return s.ad }).indexOf(k.a.uyariSesi || "uyari")
                             onActivated: (i) => { Sistem.ayarla("uyariSesi", k.uyarilar[i].ad); Sistem.sesOnizle(k.uyarilar[i].ad) } } }
            Satir { baslik: "Uyarı ses düzeyi"
                    Kaydirici { width: 260; solSimge: Tema.i.sesAz; sagSimge: Tema.i.ses
                                deger: (k.a.sistemSesDuzeyi !== undefined ? k.a.sistemSesDuzeyi : 70) / 100
                                onBirakildi: (d) => { Sistem.ayarla("sistemSesDuzeyi", Math.round(d * 100)); Sistem.sesOnizle(k.a.uyariSesi || "uyari") } } }
            Satir { baslik: "Açılışta ses çal"
                    Anahtar { acik: k.a.acilisSesi !== false; onDegisti: (x) => Sistem.ayarla("acilisSesi", x) } }
            Satir { baslik: "Bildirim sesleri"
                    Anahtar { acik: k.a.bildirimSesi !== false; onDegisti: (x) => Sistem.ayarla("bildirimSesi", x) } }
            Satir { baslik: "Kullanıcı arayüzü ses efektleri"; aciklama: "Ekran resmi, çöp kutusu, şarj, aygıt takma"
                    Anahtar { acik: k.a.arayuzSesleri !== false; onDegisti: (x) => Sistem.ayarla("arayuzSesleri", x) } }
            Satir { baslik: "Ses değiştirildiğinde geri bildirim çal"; cizgi: false
                    Anahtar { acik: k.a.sesGeriBildirim !== false; onDegisti: (x) => Sistem.ayarla("sesGeriBildirim", x) } }
        }
    }
}
