#pragma once
// Angora: pencerenin belirli bölgelerinin arkasını KWin'e bulanıklaştırtır (macOS "buzlu cam").
// KWindowEffects → Wayland'de org_kde_kwin_blur; layer-shell yüzeylerinde (kabuk panelleri) de çalışır.
// bolgeler: pencere koordinatlarında Qt.rect listesi; boşsa tüm pencere. yaricap: köşe yuvarlaklığı.
#include <QObject>
#include <QPainterPath>
#include <QPointer>
#include <QQmlEngine>
#include <QRegion>
#include <QTimer>
#include <QVariantList>
#include <QWindow>
#include <KWindowEffects>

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
        connect(&m_zaman, &QTimer::timeout, this, &Bulanik::uygula);
    }
    ~Bulanik() override
    {
        if (m_pencere)
            KWindowEffects::enableBlurBehind(m_pencere, false);
    }

    QWindow *pencere() const { return m_pencere; }
    void setPencere(QWindow *p)
    {
        if (p == m_pencere)
            return;
        if (m_pencere) {
            disconnect(m_pencere, nullptr, this, nullptr);
            KWindowEffects::enableBlurBehind(m_pencere, false);
        }
        m_pencere = p;
        if (p) {
            // Yüzey yeniden kurulunca (gizle/göster, ekran değişimi) ipucu yeniden gönderilir
            connect(p, &QWindow::visibleChanged, this, [this] { m_zaman.start(); });
            connect(p, &QWindow::screenChanged, this, [this] { m_zaman.start(); });
            connect(p, &QWindow::widthChanged, this, [this] { m_zaman.start(); });
            connect(p, &QWindow::heightChanged, this, [this] { m_zaman.start(); });
        }
        Q_EMIT degisti();
        m_zaman.start();
    }
    QVariantList bolgeler() const { return m_bolgeler; }
    void setBolgeler(const QVariantList &b)
    {
        if (b == m_bolgeler)
            return;
        m_bolgeler = b;
        Q_EMIT degisti();
        m_zaman.start();
    }
    qreal yaricap() const { return m_yaricap; }
    void setYaricap(qreal r)
    {
        if (qFuzzyCompare(r, m_yaricap))
            return;
        m_yaricap = r;
        Q_EMIT degisti();
        m_zaman.start();
    }
    bool etkin() const { return m_etkin; }
    void setEtkin(bool e)
    {
        if (e == m_etkin)
            return;
        m_etkin = e;
        Q_EMIT degisti();
        m_zaman.start();
    }
    bool destekleniyor() const { return KWindowEffects::isEffectAvailable(KWindowEffects::BlurBehind); }

Q_SIGNALS:
    void degisti();

private:
    QRegion yuvarlak(const QRectF &r) const
    {
        if (m_yaricap <= 0)
            return QRegion(r.toAlignedRect());
        QPainterPath yol;
        yol.addRoundedRect(r, m_yaricap, m_yaricap);
        return QRegion(yol.toFillPolygon().toPolygon());
    }
    void uygula()
    {
        if (!m_pencere || !m_pencere->isVisible())
            return;
        QRegion bolge;
        for (const QVariant &v : std::as_const(m_bolgeler)) {
            const QRectF r = v.toRectF();
            if (r.width() > 0 && r.height() > 0)
                bolge += yuvarlak(r);
        }
        // Bölge verilmemişse ve etkinse tüm pencere (boş QRegion = tümü)
        if (m_bolgeler.isEmpty() && m_yaricap > 0)
            bolge = yuvarlak(QRectF(QPointF(0, 0), m_pencere->size()));
        const bool ac = m_etkin && (!m_bolgeler.isEmpty() ? !bolge.isEmpty() : true);
        KWindowEffects::enableBlurBehind(m_pencere, ac, bolge);
    }

    QPointer<QWindow> m_pencere;
    QVariantList m_bolgeler;
    qreal m_yaricap = 0;
    bool m_etkin = true;
    QTimer m_zaman;
};


