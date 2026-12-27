#pragma once
// Angora: pencerenin belirli bölgelerinin arkasını KWin'e bulanıklaştırtır (macOS "buzlu cam").
// KWindowEffects → Wayland'de org_kde_kwin_blur; layer-shell yüzeylerinde (kabuk panelleri) de çalışır.
// Bölge, pencerenin kendi karesiyle birlikte gider (afterSynchronizing: çizim iş parçacığı, arayüz beklerken): ayrı
// gönderilince boyutu değişen panelin bulanıklığı bir kare önde ya da geride kalıp kenarlarda parlıyordu.
// bolgeler: pencere koordinatlarında Qt.rect listesi; boşsa tüm pencere. yaricap: köşe yuvarlaklığı.
#include <QObject>
#include <QPainterPath>
#include <QPointer>
#include <QQuickWindow>
#include <QQmlEngine>
#include <QRegion>
#include <QTimer>
#include <QVariantList>
#include <QWindow>
#include <KWindowEffects>
#include <KWayland/Client/blur.h>
#include <KWayland/Client/compositor.h>
#include <KWayland/Client/connection_thread.h>
#include <KWayland/Client/region.h>
#include <KWayland/Client/registry.h>
#include <KWayland/Client/surface.h>
#include <QGuiApplication>
#include <memory>

class Bulanik : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    Q_PROPERTY(QWindow *pencere READ pencere WRITE setPencere NOTIFY degisti)
    Q_PROPERTY(QVariantList bolgeler READ bolgeler WRITE setBolgeler NOTIFY degisti)
    Q_PROPERTY(qreal yaricap READ yaricap WRITE setYaricap NOTIFY degisti)
    Q_PROPERTY(bool etkin READ etkin WRITE setEtkin NOTIFY degisti)
    Q_PROPERTY(bool destekleniyor READ destekleniyor CONSTANT)

public:
    explicit Bulanik(QObject *ust = nullptr) : QObject(ust)
    {
        m_zaman.setSingleShot(true);
        m_zaman.setInterval(0);
        connect(&m_zaman, &QTimer::timeout, this, [this] {
            if (!m_kirli || !m_pencere || !m_pencere->isVisible())
                return;             // bu arada çizilen kare bölgeyi götürdü ya da pencere gizli
            auto *q = qobject_cast<QQuickWindow *>(m_pencere.data());
            m_yuzey = q && ortak().hazir() ? KWayland::Client::Surface::fromWindow(m_pencere) : nullptr;
            if (m_yuzey) {
                q->update();        // sahne değişmese de bir kare çizilsin; bölge o kareyle gider
            } else {                // protokol yok: KDE'nin genel yolu
                m_kirli = false;
                KWindowEffects::enableBlurBehind(m_pencere, acik(), bolge());
                m_genel = true;
            }
        });
        ortak();
    }
    ~Bulanik() override
    {
        kaldir();
    }

    QWindow *pencere() const { return m_pencere; }
    void setPencere(QWindow *p)
    {
        if (p == m_pencere)
            return;
        if (m_pencere) {
            disconnect(m_pencere, nullptr, this, nullptr);
            kaldir();
        }
        m_pencere = p;
        if (p) {
            if (auto *q = qobject_cast<QQuickWindow *>(p))
                connect(q, &QQuickWindow::afterSynchronizing, this, [this] {
                    if (m_kirli && m_yuzey) {
                        m_kirli = false;
                        uygula();
                    }
                }, Qt::DirectConnection);
            // Yüzey yeniden kurulunca (gizle/göster, ekran değişimi) ipucu yeniden gönderilir
            connect(p, &QWindow::visibleChanged, this, [this] { m_yuzey = nullptr; tazele(); });
            connect(p, &QWindow::screenChanged, this, [this] { m_yuzey = nullptr; tazele(); });
            connect(p, &QWindow::widthChanged, this, [this] { tazele(); });
            connect(p, &QWindow::heightChanged, this, [this] { tazele(); });
        }
        Q_EMIT degisti();
        tazele();
    }
    QVariantList bolgeler() const { return m_bolgeler; }
    void setBolgeler(const QVariantList &b)
    {
        if (b == m_bolgeler)
            return;
        m_bolgeler = b;
        Q_EMIT degisti();
        tazele();
    }
    qreal yaricap() const { return m_yaricap; }
    void setYaricap(qreal r)
    {
        if (qFuzzyCompare(r, m_yaricap))
            return;
        m_yaricap = r;
        Q_EMIT degisti();
        tazele();
    }
    bool etkin() const { return m_etkin; }
    void setEtkin(bool e)
    {
        if (e == m_etkin)
            return;
        m_etkin = e;
        Q_EMIT degisti();
        tazele();
    }
    bool destekleniyor() const { return KWindowEffects::isEffectAvailable(KWindowEffects::BlurBehind); }

Q_SIGNALS:
    void degisti();

private:
    void tazele()
    {
        m_kirli = true;
        m_zaman.start();
    }
    QRegion yuvarlak(const QRectF &r) const
    {
        if (m_yaricap <= 0)
            return QRegion(r.toAlignedRect());
        QPainterPath yol;
        yol.addRoundedRect(r, m_yaricap, m_yaricap);
        return QRegion(yol.toFillPolygon().toPolygon());
    }
    // Bölge verilmemişse ve etkinse tüm pencere (boş QRegion = tümü)
    QRegion bolge() const
    {
        if (m_bolgeler.isEmpty())
            return m_yaricap > 0 ? yuvarlak(QRectF(QPointF(0, 0), m_pencere->size())) : QRegion();
        QRegion b;
        for (const QVariant &v : m_bolgeler) {
            const QRectF r = v.toRectF();
            if (r.width() > 0 && r.height() > 0)
                b += yuvarlak(r);
        }
        return b;
    }
    bool acik() const { return m_etkin && (m_bolgeler.isEmpty() || !bolge().isEmpty()); }

    // Çizim iş parçacığında, arayüz iş parçacığı beklerken çalışır: istek bu karenin yüzey kaydıyla birlikte işlenir
    void uygula()
    {
        std::unique_ptr<KWayland::Client::Blur> yeni;
        if (acik()) {
            const QRegion b = bolge();
            yeni.reset(ortak().yonetici->createBlur(m_yuzey));
            if (!b.isEmpty())
                yeni->setRegion(ortak().bilesik->createRegion(b).get());
            yeni->commit();
        } else {
            ortak().yonetici->removeBlur(m_yuzey);
        }
        m_onceki = std::move(m_blur);      // yeni kare işlenene kadar eskisi yaşasın
        m_blur = std::move(yeni);
    }
    void kaldir()
    {
        if (m_genel && m_pencere)
            KWindowEffects::enableBlurBehind(m_pencere, false);
        else if (m_yuzey && m_yuzey->isValid() && ortak().hazir())
            ortak().yonetici->removeBlur(m_yuzey);
        m_genel = false;
        m_yuzey = nullptr;
    }

    // Süreç başına tek bağlantı
    struct Ortak {
        KWayland::Client::BlurManager *yonetici = nullptr;
        KWayland::Client::Compositor *bilesik = nullptr;
        bool hazir() const { return yonetici && bilesik; }
    };
    static Ortak &ortak()
    {
        using namespace KWayland::Client;
        static Ortak o;
        static Registry *kayit = nullptr;
        if (!kayit) {
            auto *b = ConnectionThread::fromApplication(qApp);
            if (!b)
                return o;     // Wayland değil
            kayit = new Registry(qApp);
            kayit->create(b);
            connect(kayit, &Registry::blurAnnounced, qApp, [](quint32 ad, quint32 surum) {
                if (!o.yonetici)
                    o.yonetici = kayit->createBlurManager(ad, surum, qApp);
            });
            connect(kayit, &Registry::compositorAnnounced, qApp, [](quint32 ad, quint32 surum) {
                if (!o.bilesik)
                    o.bilesik = kayit->createCompositor(ad, surum, qApp);
            });
            kayit->setup();
            b->roundtrip();
        }
        return o;
    }

    QPointer<QWindow> m_pencere;
    QVariantList m_bolgeler;
    qreal m_yaricap = 0;
    bool m_etkin = true;
    bool m_kirli = false;
    bool m_genel = false;          // KWindowEffects yolu kullanıldı
    QPointer<KWayland::Client::Surface> m_yuzey;
    std::unique_ptr<KWayland::Client::Blur> m_blur, m_onceki;
    QTimer m_zaman;
};


