#include "ui/world.h"
#include "app/logger.h"
#include "app/settings.h"
#include "net/client.h"
#include "system/platform.h"
#include <QFile>
#include <QGuiApplication>
#include <QLocale>
#include <QTimeZone>
#include <QtConcurrent/QtConcurrentRun>
#include <QtMath>

namespace {

constexpr int kWeatherMs = 25 * 60 * 1000;

struct Town { QString name, others, land; double latitude, longitude; };

// GeoNames' towns of more than 15,000 people, the largest first
const QList<Town> &allTowns() {
    static const QList<Town> towns = [] {
        QList<Town> list;
        QFile file(QStringLiteral(":/" MAIN_MODULE_URI "/resources/towns.txt"));
        if (!file.open(QIODevice::ReadOnly)) return list;
        const QStringList lines = QString::fromUtf8(file.readAll()).split(QLatin1Char('\n'), Qt::SkipEmptyParts);
        list.reserve(lines.size());
        for (const QString &line : lines)
            if (const QStringList row = line.split(QLatin1Char('\t')); row.size() == 5)
                list.append({row[0], row[1], row[2], row[3].toDouble(), row[4].toDouble()});
        return list;
    }();
    return towns;
}

// the first day of the Chinese year, and the full moon of its eighth month
struct Year { int year; QDate first, harvest; };
const QList<Year> &years() {
    static const QList<Year> list{
        {2026, {2026, 2, 17}, {2026, 9, 25}}, {2027, {2027, 2, 6}, {2027, 9, 15}},   {2028, {2028, 1, 26}, {2028, 10, 3}},
        {2029, {2029, 2, 13}, {2029, 9, 22}}, {2030, {2030, 2, 3}, {2030, 9, 12}},   {2031, {2031, 1, 23}, {2031, 10, 1}},
        {2032, {2032, 2, 11}, {2032, 9, 19}}, {2033, {2033, 1, 31}, {2033, 9, 8}},   {2034, {2034, 2, 19}, {2034, 9, 27}},
        {2035, {2035, 2, 8}, {2035, 9, 16}},  {2036, {2036, 1, 28}, {2036, 10, 4}},  {2037, {2037, 2, 15}, {2037, 9, 24}},
        {2038, {2038, 2, 4}, {2038, 9, 13}},  {2039, {2039, 1, 24}, {2039, 10, 2}},  {2040, {2040, 2, 12}, {2040, 9, 20}},
        {2041, {2041, 2, 1}, {2041, 9, 10}},  {2042, {2042, 1, 22}, {2042, 9, 28}},  {2043, {2043, 2, 10}, {2043, 9, 17}},
        {2044, {2044, 1, 30}, {2044, 10, 5}}, {2045, {2045, 2, 17}, {2045, 9, 25}}};
    return list;
}

// Shou Xing's formula for this century
QDate winterSolstice(int year) {
    const int y = year % 100;
    return {year, 12, int(y * 0.2422 + 21.94) - y / 4};
}

}

World::World(QObject *parent) : QObject(parent) {
    m_minute.setInterval(60 * 1000);
    connect(&m_minute, &QTimer::timeout, this, &World::turn);
    m_minute.start();
    m_weatherLater.setSingleShot(true);
    connect(&m_weatherLater, &QTimer::timeout, this, &World::askWeather);
    connect(qGuiApp, &QGuiApplication::applicationStateChanged, this, [this](Qt::ApplicationState state) {
        if (state != Qt::ApplicationActive) return;
        turn();
        if (!m_weatherLater.isActive()) askWeather();
    });
    turn();
    // delayed to keep out of start-up's way
    m_weatherLater.start(8000);
}

World::~World() {
    m_cancel.cancel();
    m_runs.waitAll("World");
}

QDateTime World::now() const { return m_pretended.isValid() ? m_pretended : QDateTime::currentDateTime(); }

QString World::town() const { return Settings::instance().get(Config::Town); }

QPointF World::place() const {
    const QStringList at = Settings::instance().get(Config::TownAt).split(QLatin1Char(','));
    if (at.size() == 2) return {at[0].toDouble(), at[1].toDouble()};
    static const QPointF land = Platform::landAt();
    return land;
}

double World::hour() const {
    const QTime time = now().time();
    return time.hour() + time.minute() / 60.0;
}

double World::sunAt(const QDateTime &when, QPointF place) {
    const QDateTime utc = when.toUTC();
    const double tilt = -23.44 * std::cos(2 * M_PI * (utc.date().dayOfYear() + 10) / 365.0);
    const double angle = (utc.time().msecsSinceStartOfDay() / 3600000.0 - 12) * 15 + place.y();
    const double height = std::sin(qDegreesToRadians(place.x())) * std::sin(qDegreesToRadians(tilt))
                          + std::cos(qDegreesToRadians(place.x())) * std::cos(qDegreesToRadians(tilt)) * std::cos(qDegreesToRadians(angle));
    return qRadiansToDegrees(std::asin(std::clamp(height, -1.0, 1.0)));
}

double World::moonAt(const QDateTime &when) {
    // days from one new moon to the next, counted from that of 6 January 2000
    constexpr double month = 29.530588853;
    const double days = (when.toSecsSinceEpoch() - 947182440) / 86400.0;
    return days / month - std::floor(days / month);
}

int World::coldDayOn(QDate day) {
    const QDate from = winterSolstice(day.month() == 12 ? day.year() : day.year() - 1);
    const qint64 n = from.daysTo(day) + 1;
    return n >= 1 && n <= 81 ? int(n) : 0;
}

QString World::feastOn(QDate day) {
    const int at = day.month() * 100 + day.day();
    if (at == 1231 || at == 101) return QStringLiteral("newyear");
    for (const Year &one : years()) {
        if (one.year != day.year()) continue;
        if (const qint64 n = one.first.daysTo(day); n >= -1 && n <= 4) return QStringLiteral("spring");
        else if (n == 14) return QStringLiteral("lanterns");
        if (one.harvest == day) return QStringLiteral("midautumn");
    }
    if (at >= 813 && at <= 816) return QStringLiteral("obon");
    if (at == 1031) return QStringLiteral("halloween");
    if (day == winterSolstice(day.year())) return QStringLiteral("solstice");
    if (at >= 1224 && at <= 1226) return QStringLiteral("christmas");
    return {};
}

void World::turn() {
    const QDateTime at = now();
    const QPointF here = place();
    m_sun = sunAt(at, here);
    m_rising = sunAt(at.addSecs(600), here) > m_sun;
    m_moon = moonAt(at);
    static const QStringList seasons{QStringLiteral("winter"), QStringLiteral("spring"), QStringLiteral("summer"), QStringLiteral("autumn")};
    m_season = seasons[(at.date().month() % 12 / 3 + (here.x() < 0 ? 2 : 0)) % 4];
    m_feast = feastOn(at.date());
    m_coldDay = coldDayOn(at.date());
    emit turned();
}

QVariantList World::towns(const QString &words) const {
    QVariantList found;
    const QString wanted = words.trimmed();
    if (wanted.isEmpty()) return found;
    for (const Town &town : allTowns()) {
        bool fits = town.name.startsWith(wanted, Qt::CaseInsensitive);
        for (const QString &other : fits ? QStringList() : town.others.split(QLatin1Char(',')))
            fits = fits || other.startsWith(wanted, Qt::CaseInsensitive);
        if (!fits) continue;
        found.append(QVariantMap{{"name", town.name}, {"land", QLocale::territoryToString(QLocale::codeToTerritory(town.land))},
                                 {"latitude", town.latitude}, {"longitude", town.longitude}});
        if (found.size() == 6) break;
    }
    return found;
}

void World::setTown(const QVariantMap &town) {
    Settings &settings = Settings::instance();
    settings.set(Config::Town, town.isEmpty() ? QString() : QStringLiteral("%1, %2").arg(town.value("name").toString(), town.value("land").toString()));
    settings.set(Config::TownAt, town.isEmpty() ? QString() : QStringLiteral("%1,%2").arg(town.value("latitude").toDouble()).arg(town.value("longitude").toDouble()));
    emit townChanged();
    m_cancel.cancel();
    m_cancel = CancelToken{};
    m_askedAt = 0;
    m_weather.clear();
    m_fall = m_wind = 0;
    emit weatherChanged();
    turn();
    askWeather();
}

void World::askWeather() {
    if (m_pretending || town().isEmpty() || Platform::quiet() || QGuiApplication::applicationState() != Qt::ApplicationActive) return;
    const qint64 left = m_askedAt + kWeatherMs - QDateTime::currentMSecsSinceEpoch();
    if (m_askedAt > 0 && left > 0) return m_weatherLater.start(int(left));
    m_askedAt = QDateTime::currentMSecsSinceEpoch();
    m_weatherLater.start(kWeatherMs);
    const QPointF at = place();
    m_runs.add(QtConcurrent::run([this, at, cancel = m_cancel] {
        QJsonObject now;
        try {
            Client client(cancel, false);
            now = client.get(QStringLiteral("https://api.open-meteo.com/v1/forecast?latitude=%1&longitude=%2&current=weather_code,wind_speed_10m")
                                 .arg(at.x()).arg(at.y())).toJsonObject().value(QLatin1String("current")).toObject();
        } catch (const std::exception &error) {
            if (!cancel.isCancelled()) logInfo() << "World" << "no weather:" << error.what();
        }
        if (cancel.isCancelled() || !now.contains(QLatin1String("weather_code"))) return;
        QMetaObject::invokeMethod(this, [this, cancel, code = now.value(QLatin1String("weather_code")).toInt(),
                                         wind = now.value(QLatin1String("wind_speed_10m")).toDouble()] {
            if (!cancel.isCancelled()) takeWeather(code, wind / 60);
        }, Qt::QueuedConnection);
    }));
}

// the World Meteorological Organization's codes
void World::takeWeather(int code, double wind) {
    m_wind = std::clamp(wind, 0.0, 1.0);
    m_fall = 0;
    if (code >= 95) m_weather = QStringLiteral("storm");
    else if ((code >= 71 && code <= 77) || code == 85 || code == 86) m_weather = QStringLiteral("snow");
    else if (code >= 51) m_weather = QStringLiteral("rain");
    else if (code >= 45) m_weather = QStringLiteral("fog");
    else m_weather = code >= 2 ? QStringLiteral("clouds") : QStringLiteral("clear");
    if (code >= 51) {
        const int step = code >= 95 ? 5 : code >= 80 && code <= 82 ? 2 * (code - 80) + 1 : code == 85 ? 1 : code == 86 ? 5 : code % 10;
        m_fall = step <= 1 ? 0.35 : step <= 3 ? 0.65 : 1;
    }
    emit weatherChanged();
}

void World::pretend(const QVariantMap &what) {
    m_pretending = !what.isEmpty();
    m_pretended = QDateTime::fromString(what.value("at").toString(), Qt::ISODate);
    m_weather = what.value("weather").toString();
    m_fall = what.value("fall").toDouble();
    m_wind = what.value("wind").toDouble();
    turn();
    emit weatherChanged();
}
