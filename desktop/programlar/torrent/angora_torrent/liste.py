"""QML liste modelleri. Yenilenince yalnız değişen satırlar bildirilir: kaydırma yeri, seçim ve üzerine gelme yerinde kalır."""
from PySide6.QtCore import Property, QAbstractListModel, QModelIndex, Qt, Signal


class Liste(QAbstractListModel):
    """Her satır "id" alanı olan bir sözlük; QML'de `v` rolüyle okunur."""
    sayiDegisti = Signal()
    V = Qt.ItemDataRole.UserRole + 1

    def __init__(self, ust=None):
        super().__init__(ust)
        self.l = []

    sayi = Property(int, lambda s: len(s.l), notify=sayiDegisti)

    def rowCount(self, ust=QModelIndex()):  # noqa: B008
        return 0 if ust.isValid() else len(self.l)

    def roleNames(self):
        return {self.V: b"v"}

    def data(self, i, rol=Qt.ItemDataRole.DisplayRole):
        return self.l[i.row()] if rol == self.V and 0 <= i.row() < len(self.l) else None

    def guncelle(self, yeni):
        n = len(self.l)
        istenen = {s["id"] for s in yeni}
        for i in range(len(self.l) - 1, -1, -1):
            if self.l[i]["id"] not in istenen:
                self.beginRemoveRows(QModelIndex(), i, i)
                del self.l[i]
                self.endRemoveRows()
        # Çok satır birden gelirse (ilk doldurma) tek tek araya sokmak yerine sıfırdan
        if len(yeni) - len(self.l) > 300:
            self.beginResetModel()
            self.l = list(yeni)
            self.endResetModel()
        else:
            var = {s["id"] for s in self.l}
            for i, s in enumerate(yeni):
                if i < len(self.l) and self.l[i]["id"] == s["id"]:
                    if self.l[i] != s:
                        self.l[i] = s
                        self.dataChanged.emit(self.index(i), self.index(i), [self.V])
                elif s["id"] not in var:
                    self.beginInsertRows(QModelIndex(), i, i)
                    self.l.insert(i, s)
                    self.endInsertRows()
                else:
                    j = next(j for j in range(i + 1, len(self.l)) if self.l[j]["id"] == s["id"])
                    self.beginMoveRows(QModelIndex(), j, j, QModelIndex(), i)
                    self.l.insert(i, self.l.pop(j))
                    self.endMoveRows()
                    if self.l[i] != s:
                        self.l[i] = s
                        self.dataChanged.emit(self.index(i), self.index(i), [self.V])
        if len(self.l) != n:
            self.sayiDegisti.emit()


class Agac(Liste):
    """Dosya ağacı: klasörler açılıp kapanır, öncelik klasöre verilince altındaki her dosyaya gider."""
    degisti = Signal()

    def __init__(self, ust=None):
        super().__init__(ust)
        self.kur([], [])

    def kur(self, dosyalar, oncelik):
        self.dosyalar, self.oncelik, self.inen = dosyalar, oncelik, {}
        self.acik = None             # None: henüz dokunulmadı → ilk iki düzey açık (çok dosyada yalnız ilki)
        self.klasorler = {}          # yol → altındaki dosya sıraları
        for d in dosyalar:
            p = d["yol"].split("/")
            for n in range(1, len(p)):
                self.klasorler.setdefault("/".join(p[:n]), []).append(d["i"])
        self._boyut = {d["i"]: d["boyut"] for d in dosyalar}
        # Klasörler ve dosyalar ada göre; klasör önce
        self._cocuk = {}
        for k in self.klasorler:
            self._cocuk.setdefault(k.rpartition("/")[0], []).append((0, k.rpartition("/")[2].lower(), k, None))
        for d in dosyalar:
            ust, _, ad = d["yol"].rpartition("/")
            self._cocuk.setdefault(ust, []).append((1, ad.lower(), d["yol"], d["i"]))
        for c in self._cocuk.values():
            c.sort(key=lambda x: x[:3])
        self.ciz()

    def acik_mi(self, k):
        return k in self.acik if self.acik is not None else k.count("/") < (1 if len(self.dosyalar) > 200 else 2)

    def _onc(self, i):
        return self.oncelik[i] if i < len(self.oncelik) else 4

    def ciz(self, inen=None):
        if inen is not None:
            self.inen = inen
        l = []

        def gez(ust, derinlik):
            for tur, _, yol, i in self._cocuk.get(ust, ()):
                sira = [i] if tur else self.klasorler[yol]
                boyut = sum(self._boyut[x] for x in sira)
                inen_ = sum(self.inen.get(x, 0) for x in sira)
                onc = {self._onc(x) for x in sira}
                l.append({"id": ("d:" if tur else "k:") + yol, "ad": yol.rpartition("/")[2], "yol": yol, "klasor": not tur, "derinlik": derinlik,
                          "boyut": float(boyut), "oran": inen_ / boyut if boyut else 1.0, "oncelik": onc.pop() if len(onc) == 1 else -1,
                          "secili": sum(1 for x in sira if self._onc(x)) / len(sira), "acik": not tur and self.acik_mi(yol)})
                if not tur and self.acik_mi(yol):
                    gez(yol, derinlik + 1)
        gez("", 0)
        self.guncelle(l)

    def ac_kapat(self, yol):
        if self.acik is None:
            self.acik = {k for k in self.klasorler if self.acik_mi(k)}
        self.acik ^= {yol}
        self.ciz()

    def siralar(self, kimlik):
        """Satır kimliği → torrent dosya sıraları."""
        if kimlik.startswith("k:"):
            return list(self.klasorler.get(kimlik[2:], []))
        return [d["i"] for d in self.dosyalar if d["yol"] == kimlik[2:]]

    def ayarla(self, siralar, oncelik):
        en = max([d["i"] for d in self.dosyalar] or [-1]) + 1
        self.oncelik += [4] * (en - len(self.oncelik))
        for i in siralar:
            self.oncelik[i] = oncelik
        self.ciz()
        self.degisti.emit()

    def secilen_boyut(self):
        return sum(b for i, b in self._boyut.items() if self._onc(i))
