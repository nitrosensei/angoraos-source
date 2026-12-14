import QtQuick
import QtQuick.Dialogs
import Angora

Kaydirma {
    id: k
    property string avatar: Ayar.avatar()
    // Memoji Stüdyosu'ndan dönünce (hesap resmi orada değişmiş olabilir) resim yenilenir
    Connections {
        target: k.Window.window; ignoreUnknownSignals: true
        function onActiveChanged() { if (k.Window.window && k.Window.window.active) { k.avatar = ""; k.avatar = Ayar.avatar() } }
    }
    Connections { target: Sistem; function onIslemBitti(t, b, m) { if (t === "parola" || t === "makine") iletisim.bilgi(b ? "Kaydedildi" : "Kaydedilemedi", m) } }
    Column {
        width: parent.width; spacing: 18
        Column {
            anchors.horizontalCenter: parent.horizontalCenter; spacing: 8
            ProfilResmi {
                anchors.horizontalCenter: parent.horizontalCenter
                boyut: 96; kaynak: k.avatar; memoji: Ayar.memoji(); ad: Sistem.durum.tamAd; yazi: Tema.yazi; onbellek: false
                halkaRengi: Tema.koyu ? "#26FFFFFF" : "#1A000000"
                MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: resimSec.open() }
            }
            Text { anchors.horizontalCenter: parent.horizontalCenter; text: Sistem.durum.tamAd; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: 20; font.weight: Font.Bold }
            Text { anchors.horizontalCenter: parent.horizontalCenter; text: Sistem.durum.kullanici + "@" + Sistem.durum.makine; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: 12 }
        }
        Grup {
            // Memoji Stüdyosu'nda oluşturulan Memoji hesap resmi yapılır (--profil: "Bitti" deyince resim de ayarlanır)
            Satir { baslik: "Memoji"; aciklama: "Kendinize benzeyen bir Memoji'yi hesap resmi yapın"
                    Dugme { yazi: Ayar.memoji() !== "" ? "Memoji'yi Düzenle…" : "Memoji Oluştur…"
                            onTiklandi: Sistem.calistir(Ayar.memoji() !== "" ? ["angora-memoji", "--profil", "--duzenle", "0"] : ["angora-memoji", "--profil"]) } }
            Satir { baslik: "Ad"; Alan { width: 240; text: Sistem.durum.tamAd; onEditingFinished: Ayar.tamAdAyarla(text) } }
            Satir { baslik: "Parola"; Dugme { yazi: "Parolayı Değiştir…"; onTiklandi: iletisim.soru("Mevcut parola", "", "Devam", function (eski) {
                        iletisim.soru("Yeni parola", "En az 8 karakter önerilir.", "Değiştir", function (yeni) { Sistem.parolaDegistir(eski, yeni) }, { alan: true, parola: true }) },
                        { alan: true, parola: true }) } }
            // Mobil (tablet/telefon): kilit ekranı rakam kodu; kodu kabuk kendi tam ekran tuş takımıyla sorar
            Satir { visible: Sistem.durum.mobil === true; baslik: "Kilit Ekranı Kodu"
                    Dugme { yazi: "Kodu Ayarla…"; onTiklandi: Sistem.kabugaIstek("kilit-kodu") } }
            // Mobil: ön kamerayla yüz tanıma (kamera ve model yoksa satır hiç görünmez)
            Satir { visible: Sistem.durum.mobil === true && Yuz.destekleniyor; baslik: "Yüz Tanıma"; simge: 0xF0C7B; ok: true
                    aciklama: Yuz.kayitli ? "Açık" : "Kapalı"; onTiklandi: p.git("yuz") }
            Satir { baslik: "Bilgisayar adı"; cizgi: false
                    Alan { width: 240; text: Sistem.durum.makine; validator: RegularExpressionValidator { regularExpression: /[a-zA-Z0-9-]{1,63}/ }
                           onEditingFinished: if (text !== Sistem.durum.makine) Sistem.makineAdiAyarla(text) } }
        }
        Grup {
            Satir { simge: Tema.i.kullanici; baslik: "Kullanıcılar ve Gruplar"; ok: true; cizgi: false; onTiklandi: p.git("kullanici") }
        }
    }
    FileDialog { id: resimSec; title: "Profil resmi seçin"; nameFilters: ["Resimler (*.jpg *.jpeg *.png)"]
                 onAccepted: { Ayar.avatarAyarla(String(selectedFile)); k.avatar = ""; k.avatar = Ayar.avatar() } }
}
