// angora-ekran-ayna: ekran yansıtma (macOS "Ekranı Yansıt"). kscreen-doctor yansıtmayı ayarlayamadığı için
// libkscreen ile KWin'e doğrudan replicationSource verilir; KWin ayarı kalıcı olarak saklar.
//   angora-ekran-ayna <kaynak> <hedef>   hedef ekran kaynağın görüntüsünü gösterir (ör. eDP-1 HDMI-A-1)
//   angora-ekran-ayna --kapat            tüm yansıtmalar kapanır, ekranlar yan yana dizilir (genişlet)
//   angora-ekran-ayna --durum            JSON: { "hedef": "kaynak", ... }
#include <QGuiApplication>
#include <QJsonDocument>
#include <QJsonObject>
#include <QTextStream>
#include <KScreen/Config>
#include <KScreen/GetConfigOperation>
#include <KScreen/Output>
#include <KScreen/SetConfigOperation>
#include <algorithm>

static KScreen::OutputPtr bul(const KScreen::ConfigPtr &c, const QString &ad)
{
    for (const auto &o : c->outputs())
        if (o->name() == ad) return o;
    return {};
}

int main(int argc, char **argv)
{
    qputenv("KSCREEN_BACKEND_INPROCESS", "1");
    QGuiApplication uyg(argc, argv);
    const QStringList a = uyg.arguments().mid(1);
    QTextStream hata(stderr), cikti(stdout);
    if (a.isEmpty() || (a[0] != QLatin1String("--kapat") && a[0] != QLatin1String("--durum") && a.size() < 2)) {
        hata << "kullanım: angora-ekran-ayna <kaynak> <hedef> | --kapat | --durum\n";
        return 2;
    }
    KScreen::GetConfigOperation al;
    if (!al.exec() || !al.config()) {
        hata << "ekran yapılandırması okunamadı: " << al.errorString() << "\n";
        return 1;
    }
    KScreen::ConfigPtr c = al.config();

    if (a[0] == QLatin1String("--durum")) {
        QJsonObject j;
        for (const auto &o : c->outputs()) {
            if (!o->replicationSource()) continue;
            const auto k = c->output(o->replicationSource());
            if (k) j.insert(o->name(), k->name());
        }
        cikti << QJsonDocument(j).toJson(QJsonDocument::Compact) << "\n";
        return 0;
    }

    if (a[0] == QLatin1String("--kapat")) {
        // Yansıtılanlar kaynağın sağına sırayla dizilir
        int sag = 0;
        QList<KScreen::OutputPtr> yansilar;
        for (const auto &o : c->outputs()) {
            if (!o->isConnected() || !o->isEnabled()) continue;
            if (o->replicationSource()) yansilar << o;
            else sag = std::max(sag, o->pos().x() + c->logicalSizeForOutputInt(*o).width());
        }
        if (yansilar.isEmpty()) return 0;
        for (const auto &o : yansilar) {
            o->setReplicationSource(0);
            o->setExplicitLogicalSize(QSizeF());
            o->setPos(QPoint(sag, 0));
            sag += c->logicalSizeForOutputInt(*o).width();
        }
    } else {
        const auto kaynak = bul(c, a[0]), hedef = bul(c, a[1]);
        if (!kaynak || !hedef || kaynak == hedef) {
            hata << "ekran bulunamadı\n";
            return 1;
        }
        hedef->setEnabled(true);
        hedef->setReplicationSource(kaynak->id());
        hedef->setExplicitLogicalSize(c->logicalSizeForOutput(*kaynak));
        hedef->setPos(kaynak->pos());
    }
    if (!KScreen::Config::canBeApplied(c)) {
        hata << "bu ekran düzeni uygulanamıyor\n";
        return 1;
    }
    KScreen::SetConfigOperation uygula(c);
    if (!uygula.exec()) {
        hata << "uygulanamadı: " << uygula.errorString() << "\n";
        return 1;
    }
    return 0;
}
