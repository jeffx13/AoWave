#pragma once
#include <QDateTime>
#include <QObject>
#include <QPointF>
#include <QTimer>
#include <QVariantList>
#include <qqmlintegration.h>
#include "app/async.h"

class World : public QObject {
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON
    // as picked, "London, United Kingdom", or empty
    Q_PROPERTY(QString town READ town NOTIFY townChanged FINAL)
    Q_PROPERTY(double hour READ hour NOTIFY turned FINAL)
    // how many degrees the sun stands over the horizon, and whether it climbs
    Q_PROPERTY(double sun READ sun NOTIFY turned FINAL)
    Q_PROPERTY(bool rising READ rising NOTIFY turned FINAL)
    // 0 is new, 0.5 full
    Q_PROPERTY(double moon READ moon NOTIFY turned FINAL)
    Q_PROPERTY(QString season READ season NOTIFY turned FINAL)
    // newyear, spring, lanterns, obon, midautumn, halloween, solstice, christmas or empty
    Q_PROPERTY(QString feast READ feast NOTIFY turned FINAL)
    // of the eighty-one after the winter solstice, from 1; 0 at other times
    Q_PROPERTY(int coldDay READ coldDay NOTIFY turned FINAL)
    // over the town: clear, clouds, fog, rain, snow or storm; empty as long as none is known
    Q_PROPERTY(QString weather READ weather NOTIFY weatherChanged FINAL)
    // how hard it comes down and blows, from 0 to 1
    Q_PROPERTY(double fall READ fall NOTIFY weatherChanged FINAL)
    Q_PROPERTY(double wind READ wind NOTIFY weatherChanged FINAL)
public:
    explicit World(QObject *parent = nullptr);
    ~World() override;

    QString town() const;
    double hour() const;
    double sun() const { return m_sun; }
    bool rising() const { return m_rising; }
    double moon() const { return m_moon; }
    QString season() const { return m_season; }
    QString feast() const { return m_feast; }
    int coldDay() const { return m_coldDay; }
    QString weather() const { return m_weather; }
    double fall() const { return m_fall; }
    double wind() const { return m_wind; }

    // towns whose name starts with words, largest first, as {name, land, latitude, longitude}
    Q_INVOKABLE QVariantList towns(const QString &words) const;
    Q_INVOKABLE void setTown(const QVariantMap &town);
    // a made-up moment and weather for a drawing, {at, weather, fall, wind}
    Q_INVOKABLE void pretend(const QVariantMap &what);

    static double sunAt(const QDateTime &when, QPointF place);
    static double moonAt(const QDateTime &when);
    static QString feastOn(QDate day);
    static int coldDayOn(QDate day);

signals:
    void townChanged();
    void turned();
    void weatherChanged();

private:
    QDateTime now() const;
    QPointF place() const;
    void turn();
    void askWeather();
    void takeWeather(int code, double wind);

    QTimer m_minute, m_weatherLater;
    QDateTime m_pretended;
    double m_sun = 0, m_moon = 0, m_fall = 0, m_wind = 0;
    bool m_rising = false, m_pretending = false;
    int m_coldDay = 0;
    qint64 m_askedAt = 0;
    QString m_season, m_feast, m_weather;
    CancelToken m_cancel;
    RunSet m_runs;
};
