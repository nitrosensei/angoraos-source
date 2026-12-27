import QtQuick
import QtQuick.Controls.Basic as C
import Angora

C.Popup {
    id: a
    property var ana
    property var hesapEkle
    property string acik: ""        // düzenlenen hesap
    parent: C.Overlay.overlay; modal: true; focus: true; padding: 0
    width: Math.min(560, parent.width - 40); height: Math.min(640, parent.height - 60); x: (parent.width - width) / 2; y: (parent.height - height) / 2
    C.Overlay.modal: Rectangle { color: "#40000000" }
    background: Rectangle { radius: 14; color: Tema.zemin; border.color: Tema.cizgi }
    contentItem: Item {
        Text { x: 22; y: 18; text: "Posta Ayarları"; color: Tema.metin; font.family: Tema.yazi; font.pixelSize: Tema.yz(17); font.weight: Font.Bold }
        SimgeDugme { anchors.right: parent.right; anchors.rightMargin: 14; y: 14; kod: Tema.i.kapat; ad: "Kapat"; onTiklandi: a.close() }
        Kaydirma {
            anchors.fill: parent; anchors.topMargin: 48
            Column {
                width: parent.width; spacing: 20
                Grup {
                    baslik: "Hesaplar"
                    Repeater {
                        model: Posta.hesaplar
                        Column {
                            id: hs
                            required property var modelData
                            width: parent.width
                            Satir { baslik: hs.modelData.eposta; simge: 0xF01EE; simgeRenk: hs.modelData.renk; tiklanir: true; onTiklandi: a.acik = a.acik === hs.modelData.kimlik ? "" : hs.modelData.kimlik
                                    aciklama: ({ cevrimici: "Bağlı", baglaniyor: "Bağlanıyor…", cevrimdisi: hs.modelData.metin || "Çevrimdışı", giris: hs.modelData.metin })[hs.modelData.durum] || ""
                                    Simge { kod: a.acik === hs.modelData.kimlik ? Tema.i.yukari : Tema.i.asagi; color: Tema.metin3; boyut: 18 } }
                            Column {
                                visible: a.acik === hs.modelData.kimlik; x: 48; width: parent.width - 62; spacing: 6; topPadding: 10; bottomPadding: 14
                                Text { text: "Hesap adı (kenar çubuğunda görünür)"; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: Tema.yz(12) }
                                Alan { width: parent.width; ad: "Hesap adı"; placeholderText: hs.modelData.eposta; text: hs.modelData.etiket === hs.modelData.eposta ? "" : hs.modelData.etiket
                                       onEditingFinished: Posta.hesapGuncelle(hs.modelData.kimlik, { etiket: text.trim() }) }
                                Text { text: "Gönderen adı"; topPadding: 4; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: Tema.yz(12) }
                                Alan { width: parent.width; ad: "Gönderen adı"; text: hs.modelData.ad; onEditingFinished: if (text !== hs.modelData.ad) Posta.hesapGuncelle(hs.modelData.kimlik, { ad: text }) }
                                Text { text: "İmza"; color: Tema.metin2; font.family: Tema.yazi; font.pixelSize: Tema.yz(12); topPadding: 4 }
                                Rectangle { width: parent.width; height: Math.max(76, im.contentHeight + 18); radius: 7; color: Tema.koyu ? "#1C1C1E" : "#FFFFFF"; border.color: im.activeFocus ? Tema.vurgu : Tema.kenar
                                    TextEdit { id: im; anchors.fill: parent; anchors.margins: 9; text: hs.modelData.imza; textFormat: TextEdit.PlainText; wrapMode: TextEdit.Wrap; selectByMouse: true; color: Tema.metin; selectionColor: Tema.secim; font.family: Tema.yazi; font.pixelSize: Tema.yz(13); Accessible.name: "İmza"
                                               onActiveFocusChanged: if (!activeFocus && text !== hs.modelData.imza) Posta.hesapGuncelle(hs.modelData.kimlik, { imza: text }) } }
                                Row { spacing: 8; topPadding: 6
                                    Dugme { yazi: "Yeniden Giriş Yap"; onTiklandi: { a.close(); a.hesapEkle.ac(hs.modelData) } }
                                    Dugme { yazi: "Hesabı Kaldır"; tehlike: true; onTiklandi: a.ana.iletisim.soru("“" + hs.modelData.eposta + "” bu bilgisayardan kaldırılsın mı?", "İletiler sunucuda durmaya devam eder. Henüz gönderilmemiş iletiler silinir.", "Kaldır", function () { Posta.hesapSil(hs.modelData.kimlik); if (!Posta.hesaplar.length) a.close() }, { tehlike: true }) } }
                            }
                        }
                    }
                    Satir { baslik: "Hesap Ekle…"; simge: Tema.i.arti; simgeRenk: Tema.gri; ok: true; cizgi: false; onTiklandi: { a.close(); a.hesapEkle.ac(null) } }
                }
                Grup {
                    baslik: "Genel"
                    Satir { baslik: "Yeni posta bildirimleri"; aciklama: "Posta kapalıyken de haber verilir"; Anahtar { acik: Posta.ayarlar.bildirim; onDegisti: (x) => Posta.ayarla("bildirim", x) } }
                    Satir { baslik: "Açılan iletiyi okundu say"; Anahtar { acik: Posta.ayarlar.okunduSay; onDegisti: (x) => Posta.ayarla("okunduSay", x) } }
                    Satir { baslik: "Göndermeyi geri alma süresi"; Secici { width: 120; secenekler: [{ ad: "Kapalı", deger: 0 }, { ad: "8 saniye", deger: 8 }, { ad: "20 saniye", deger: 20 }]; currentIndex: ({ 0: 0, 8: 1, 20: 2 })[Posta.ayarlar.geriAlSure]; onActivated: Posta.ayarla("geriAlSure", currentValue) } }
                    Satir { baslik: "Uzak resimleri her zaman göster"; aciklama: "Açıksa gönderenler iletiyi ne zaman açtığınızı görebilir"; Anahtar { acik: Posta.ayarlar.uzakHep; onDegisti: (x) => Posta.ayarla("uzakHep", x) } }
                    Satir { baslik: "Varsayılan e-posta uygulaması"; aciklama: "Web sitelerindeki e-posta bağlantıları Posta ile açılsın"; cizgi: false; Dugme { yazi: "Varsayılan Yap"; onTiklandi: Posta.varsayilanYap() } }
                }
            }
        }
    }
}
