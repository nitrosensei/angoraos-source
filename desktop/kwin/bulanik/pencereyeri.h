#pragma once
// Angora: pencerelerin küçültülünce gideceği yeri (Dock yuvası) KWin'e bildirir. KWin'in cin lambası ve sıkıştır
// efektleri bu yeri okur; bildirilmezse pencere farenin olduğu kenara akar. Bildirim yalnız Dock'un kendi Wayland
// yüzeyine göre yapılabildiği için Qt'nin bağlantısı üzerinden (KWayland) gönderilir.
#include <QGuiApplication>
#include <QHash>
#include <QObject>
#include <QPointer>
#include <QQmlEngine>
#include <QRectF>
#include <QTimer>
#include <QVariantMap>
#include <QWindow>
#include <KWayland/Client/connection_thread.h>
#include <KWayland/Client/plasmawindowmanagement.h>
#include <KWayland/Client/registry.h>
#include <KWayland/Client/surface.h>

class PencereYeri : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    Q_PROPERTY(QWindow *pencere READ pencere WRITE setPencere NOTIFY degisti)
    Q_PROPERTY(QVariantMap yerler READ yerler WRITE setYerler NOTIFY degisti)

public:
    explicit PencereYeri(QObject *ust = nullptr) : QObject(ust)
    {
        m_zaman.setSingleShot(true);
        m_zaman.setInterval(0);
        connect(&m_zaman, &QTimer::timeout, this, &PencereYeri::uygula);
        yonetici(this);
    }
    QWindow *pencere() const { return m_pencere; }
    void setPencere(QWindow *p)
    {
        if (p == m_pencere)
            return;
        if (m_pencere)
            disconnect(m_pencere, nullptr, this, nullptr);
        m_pencere = p;
        if (p) {
            connect(p, &QWindow::visibleChanged, this, [this] { m_gonderilen.clear(); m_zaman.start(); });
            connect(p, &QWindow::screenChanged, this, [this] { m_gonderilen.clear(); m_zaman.start(); });
        }
        m_gonderilen.clear();
        Q_EMIT degisti();
        m_zaman.start();
    }
    QVariantMap yerler() const { return m_yerler; }
    void setYerler(const QVariantMap &y)
    {
        if (y == m_yerler)
            return;
        m_yerler = y;
        Q_EMIT degisti();
        m_zaman.start();
    }

Q_SIGNALS:
    void degisti();

private:
    // Süreç başına tek pencere yöneticisi (her ekranın Dock'u aynı listeyi kullanır)
    static KWayland::Client::PlasmaWindowManagement *&paylasilan()
    {
        static KWayland::Client::PlasmaWindowManagement *y = nullptr;
        return y;
    }
    static void yonetici(PencereYeri *dinleyen)
    {
        using namespace KWayland::Client;
        static Registry *kayit = nullptr;
        if (!kayit) {
            auto *b = ConnectionThread::fromApplication(qApp);
            if (!b)
                return;     // Wayland değil
            kayit = new Registry(qApp);
            kayit->create(b);
            connect(kayit, &Registry::plasmaWindowManagementAnnounced, qApp, [](quint32 ad, quint32 surum) {
                if (!paylasilan())
                    paylasilan() = kayit->createPlasmaWindowManagement(ad, surum, qApp);
            });
            kayit->setup();
        }
        const auto bagla = [dinleyen] {
            if (auto *y = paylasilan()) {
                connect(y, &PlasmaWindowManagement::windowCreated, dinleyen, [dinleyen] { dinleyen->m_zaman.start(); });
                dinleyen->m_zaman.start();
            }
        };
        if (paylasilan())
            bagla();
        else
            connect(kayit, &Registry::interfacesAnnounced, dinleyen, bagla);
    }
    static QString sade(QString k) { return k.remove(QLatin1Char('{')).remove(QLatin1Char('}')); }
    void uygula()
    {
        auto *y = paylasilan();
        if (!y || !m_pencere || !m_pencere->isVisible())
            return;
        auto *yuzey = KWayland::Client::Surface::fromWindow(m_pencere);
        if (!yuzey)
            return;
        QHash<QString, QRect> istenen;
        for (auto it = m_yerler.cbegin(); it != m_yerler.cend(); ++it)
            istenen.insert(sade(it.key()), it.value().toRectF().toRect());
        QHash<QString, QRect> gonderilen;
        const auto pencereler = y->windows();
        for (auto *p : pencereler) {
            const QString k = sade(QString::fromUtf8(p->uuid()));
            const QRect r = istenen.value(k);
            if (!r.isValid())
                continue;
            if (m_gonderilen.value(k) != r)
                p->setMinimizedGeometry(yuzey, r);
            gonderilen.insert(k, r);
        }
        m_gonderilen = gonderilen;
    }

    QPointer<QWindow> m_pencere;
    QVariantMap m_yerler;
    QHash<QString, QRect> m_gonderilen;
    QTimer m_zaman;
};
