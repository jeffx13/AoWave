#include "providers/provider.h"
#include "app/mainwindow.h"
#include "app/exception.h"
#include "app/logger.h"
#include "app/settings.h"
#include "media/player/danmaku.h"
#include <QJsonDocument>
#include <QJsonObject>
#include <QLocale>
#include <QMutex>
#include <QRegularExpression>
#include <algorithm>
#include <cmath>
#include <QFuture>
#include <QPromise>
#include <QtConcurrent/QtConcurrentRun>
#include <memory>
#include <optional>

Account::Account(const Config::Section &store, QObject *parent)
    : QObject(parent), m_store(store.path), m_fields(Settings::instance().section(store)) {
    connect(&Settings::instance(), &Settings::settingsChanged, this, [this] {
        const Fields stored = Settings::instance().section(Config::Section{m_store});
        if (stored == fields()) return;
        logInfo() << "Sources" << label() + QLatin1Char(':') << "the session changed in settings.ini";
        remember(stored);
        adopted();
    });
    connect(&Settings::instance(), &Settings::uiLanguageChanged, this, [this] {
        emit changed();
        emit loginChanged();
        if (m_standing.signedIn && m_standing.asked) refresh();
    }, Qt::QueuedConnection);
}

QString Account::pastePrompt() const {
    const QStringList need = required();
    return need.isEmpty() ? QString() : tr("Or paste a session (%1)").arg(need.join(QStringLiteral(", ")));
}

QString Account::membership() const {
    if (!m_standing.signedIn || !m_standing.asked) return {};
    if (!m_standing.member) {
        if (!m_standing.until.isValid() || m_standing.until >= QDate::currentDate()) return tr("No membership");
        const qint64 ago = m_standing.until.daysTo(QDate::currentDate());
        const QString on = m_standing.until.toString(Qt::ISODate);
        return ago == 1 ? tr("Membership expired 1 day ago, on %1").arg(on) : tr("Membership expired %1 days ago, on %2").arg(ago).arg(on);
    }
    const QString plan = m_standing.plan.isEmpty() ? tr("Member") : m_standing.plan;
    if (m_standing.lifetime) return tr("%1 · for life").arg(plan);
    if (!m_standing.until.isValid()) return plan;
    const qint64 days = QDate::currentDate().daysTo(m_standing.until);
    if (days < 0) {
        const QString on = m_standing.until.toString(Qt::ISODate);
        return days == -1 ? tr("Membership expired 1 day ago, on %1").arg(on) : tr("Membership expired %1 days ago, on %2").arg(-days).arg(on);
    }
    if (days == 0) return tr("%1 · ends today").arg(plan);
    if (days == 1) return tr("%1 · 1 day left, until %2").arg(plan, m_standing.until.toString(Qt::ISODate));
    return tr("%1 · %2 days left, until %3").arg(plan, QString::number(days), m_standing.until.toString(Qt::ISODate));
}

QString Account::tone() const {
    if (!m_standing.signedIn) return QStringLiteral("none");
    if (!m_standing.problem.isEmpty()) return QStringLiteral("bad");
    if (!m_standing.caution.isEmpty()) return QStringLiteral("warn");
    if (!m_standing.asked) return QStringLiteral("none");
    const qint64 days = m_standing.until.isValid() ? QDate::currentDate().daysTo(m_standing.until) : 365;
    if (m_standing.member) return !m_standing.lifetime && days <= 7 ? QStringLiteral("warn") : QStringLiteral("ok");
    return m_standing.until.isValid() && days < 0 ? QStringLiteral("warn") : QStringLiteral("none");
}

QString Account::plain(double number) {
    return number == std::floor(number) && std::abs(number) < 1e15 ? QString::number(number, 'f', 0) : QString::number(number, 'g', 15);
}

QString Account::expiry() const {
    if (!m_standing.signedIn || !m_standing.sessionEnds.isValid()) return {};
    if (m_standing.sessionEnds < QDateTime::currentDateTime()) return tr("Ended");
    const QString until = m_standing.sessionEnds.toString(QStringLiteral("yyyy-MM-dd HH:mm"));
    const qint64 days = QDate::currentDate().daysTo(m_standing.sessionEnds.date());
    return days >= 2 ? tr("Until %1 · %2 days left").arg(until).arg(days) : tr("Until %1").arg(until);
}

QVariantList Account::details() const {
    QVariantList rows;
    for (const auto &[label, value] : m_standing.details)
        if (!value.isEmpty()) rows.append(QVariantMap{{QStringLiteral("label"), label}, {QStringLiteral("value"), value}});
    return rows;
}

QString Account::checked() const {
    if (!m_standing.signedIn) return {};
    if (!m_standing.checkedAt.isValid()) return tr("Not checked yet");
    const QDateTime at = m_standing.checkedAt;
    return at.date() == QDate::currentDate() ? at.toString(QStringLiteral("HH:mm")) : at.toString(QStringLiteral("yyyy-MM-dd HH:mm"));
}

Account::Fields Account::fields() const {
    QMutexLocker lock(&m_fieldsMutex);
    return m_fields;
}

Account::Fields Account::parse(const QString &text, const QString &domain) {
    // a browser's export may hold every site's cookies, which are no business of this one
    const auto ours = [&domain](QString host) {
        if (host.startsWith(QLatin1String("#HttpOnly_"))) host.remove(0, 10);
        if (host.startsWith(QLatin1Char('.'))) host.remove(0, 1);
        host = host.toLower();
        return domain.isEmpty() || host.isEmpty() || host == domain || host.endsWith(QLatin1Char('.') + domain);
    };
    Fields fields;
    QString body = text.trimmed();
    if (body.startsWith(QLatin1Char('{'))) {
        const QJsonObject object = QJsonDocument::fromJson(body.toUtf8()).object();
        for (auto it = object.constBegin(); it != object.constEnd(); ++it) {
            const QString value = it->isString() ? it->toString() : it->isDouble() ? plain(it->toDouble()) : QString();
            if (!value.isEmpty()) fields.insert(it.key(), value);
        }
        return fields;
    }
    // a browser extension's cookie export
    if (body.startsWith(QLatin1Char('['))) {
        for (const QJsonValue &cookie : QJsonDocument::fromJson(body.toUtf8()).array()) {
            const QString name = cookie["name"].toString(), value = cookie["value"].toString();
            if (!name.isEmpty() && !value.isEmpty() && ours(cookie["domain"].toString())) fields.insert(name, value);
        }
        return fields;
    }
    // cookies.txt: name and value are the sixth and seventh columns
    for (const QString &line : body.split(QLatin1Char('\n'))) {
        const QStringList columns = line.trimmed().split(QLatin1Char('\t'));
        if (columns.size() >= 7 && !columns[5].isEmpty() && ours(columns[0])) fields.insert(columns[5], columns[6]);
    }
    if (!fields.isEmpty()) return fields;
    // a sign-in link carries the session as its query
    if (const int query = body.indexOf(QLatin1Char('?')); body.startsWith(QLatin1String("http")) && query > 0)
        body = body.mid(query + 1);
    if (body.startsWith(QLatin1String("Cookie:"), Qt::CaseInsensitive)) body.remove(0, 7);
    static const QRegularExpression separator(QStringLiteral("[;&\\n\\r\\t]"));
    for (const QString &part : body.split(separator, Qt::SkipEmptyParts)) {
        const int equals = part.indexOf(QLatin1Char('='));
        if (equals <= 0) continue;
        const QString name = part.left(equals).trimmed(), value = part.mid(equals + 1).trimmed();
        if (!name.isEmpty() && !value.isEmpty()) fields.insert(name, value);
    }
    return fields;
}

void Account::remember(const Fields &fields) {
    {
        QMutexLocker lock(&m_fieldsMutex);
        m_fields = fields;
    }
    emit sessionChanged();
}

void Account::keep(const Fields &session) {
    Fields stored;
    for (auto it = session.constBegin(); it != session.constEnd(); ++it)
        if (!it.value().isEmpty()) stored.insert(it.key(), it.value());
    if (stored == fields()) return;
    Settings::instance().setSection(Config::Section{m_store}, stored);
    remember(stored);
}

bool Account::signInWithText(const QString &pasted) {
    const Fields session = parse(pasted, cookieDomain());
    const QStringList need = required();
    if (need.isEmpty()) return false;
    if (!std::all_of(need.begin(), need.end(), [&](const QString &name) { return !session.value(name).isEmpty(); })) {
        MainWindow::instance().reportError(tr("That does not look like a %1 session. It has to contain %2.")
                                             .arg(label(), need.join(QStringLiteral(", "))), label());
        return false;
    }
    cancelLogin();
    keep(session);
    adopted();
    MainWindow::instance().reportDone(tr("Signed in to %1.").arg(label()));
    return true;
}

void Account::signOut() {
    cancelLogin();
    keep({});
    setStanding({});
    setBusy(false);
}

void Account::setStanding(const Standing &standing) {
    m_standing = standing;
    emit changed();
}

void Account::setBusy(bool busy) {
    if (m_busy == busy) return;
    m_busy = busy;
    emit changed();
}

void Account::setLogin(const QString &status, const QString &qr) {
    if (m_loginStatus == status && m_loginQr == qr) return;
    m_loginStatus = status;
    m_loginQr = qr;
    emit loginChanged();
}

namespace {
// ends the fetch once nothing holds the episode's source any more
struct DanmakuFetch {
    CancelToken cancel;
    // readers on any thread may start it again
    QMutex lock;
    std::optional<QFuture<QList<DanmakuComment>>> future;
    ~DanmakuFetch() { cancel.cancel(); }
};
}

void Provider::offerDanmaku(Source &info, const QString &key, const QVariantMap &ids) {
    DanmakuSource *source = danmaku();
    if (!source) return;
    // the key names files in the cache
    static const QRegularExpression unsafe(QStringLiteral("[^A-Za-z0-9_-]"));
    info.danmakuKey = QString(key).replace(unsafe, QStringLiteral("_"));
    info.danmakuSource = [source, ids, fetch = std::make_shared<DanmakuFetch>()]() {
        // a fetch that failed starts again for its next reader
        const QMutexLocker locker(&fetch->lock);
        if (!fetch->future || (fetch->future->isFinished() && fetch->future->resultCount() == 0))
            fetch->future = QtConcurrent::run([source, ids, cancel = fetch->cancel](QPromise<QList<DanmakuComment>> &promise) {
                Client worker(cancel, false);
                // a failure, or a cancel, adds no result; the reader tells the user of a failure
                for (int attempt = 0; attempt < 2 && !cancel.isCancelled(); ++attempt) {
                    if (attempt > 0) worker.sleep(Client::retryDelayMs);
                    // the future would hold the failure where no reader looks
                    try {
                        QList<DanmakuComment> comments = source->comments(&worker, ids);
                        if (!cancel.isCancelled()) promise.addResult(std::move(comments));
                        return;
                    } catch (const AppException &e) {
                        e.log("Danmaku");
                    } catch (const std::exception &e) {
                        logWarn() << "Danmaku" << e.what();
                    }
                }
            });
        return *fetch->future;
    };
    if (DanmakuOptions::current().enabled) info.danmakuSource();
}

QVariantList Provider::sorts(int ) const {
    return {option(QStringLiteral("latest"), tr("Latest")), option(QStringLiteral("popular"), tr("Popular"))};
}

QVariantMap Provider::option(const QString &value, const QString &label, const QVariantMap &more) {
    QVariantMap option = more;
    option.insert(QStringLiteral("value"), value);
    option.insert(QStringLiteral("label"), label);
    return option;
}

QVariantMap Provider::group(const QString &key, const QString &label, const QVariantList &options,
                            const QVariantMap &more) {
    QVariantMap group = more;
    group.insert(QStringLiteral("key"), key);
    group.insert(QStringLiteral("label"), label);
    group.insert(QStringLiteral("options"), options);
    return group;
}

QVariantList Provider::yearOptions(int newest, int oldest) {
    QVariantList years;
    for (int year = newest; year >= oldest; --year) years.append(option(QString::number(year), QString::number(year)));
    return years;
}

QVariantMap Provider::statusGroup(const QStringList &values) {
    const QHash<QString, QString> labels{{QStringLiteral("airing"), tr("Airing")},
                                         {QStringLiteral("finished"), tr("Finished")},
                                         {QStringLiteral("upcoming"), tr("Upcoming")}};
    QVariantList options;
    for (const QString &value : values) options.append(option(value, labels.value(value, value)));
    return group(QStringLiteral("status"), tr("Status"), options);
}

// values in any case, winter to fall
QVariantMap Provider::seasonGroup(const QStringList &values) {
    const QHash<QString, QString> labels{{QStringLiteral("winter"), tr("Winter")}, {QStringLiteral("spring"), tr("Spring")},
                                         {QStringLiteral("summer"), tr("Summer")}, {QStringLiteral("fall"), tr("Autumn")}};
    QVariantList options;
    for (const QString &value : values) options.append(option(value, labels.value(value.toLower(), value)));
    return group(QStringLiteral("season"), tr("Season"), options);
}

QVariantList Provider::countryOptions(const QStringList &codes) {
    const QHash<QString, QString> names{
        {QStringLiteral("US"), tr("United States")}, {QStringLiteral("GB"), tr("United Kingdom")},
        {QStringLiteral("JP"), tr("Japan")}, {QStringLiteral("KR"), tr("South Korea")}, {QStringLiteral("CN"), tr("China")},
        {QStringLiteral("HK"), tr("Hong Kong")}, {QStringLiteral("TW"), tr("Taiwan")}, {QStringLiteral("IN"), tr("India")},
        {QStringLiteral("FR"), tr("France")}, {QStringLiteral("DE"), tr("Germany")}, {QStringLiteral("ES"), tr("Spain")},
        {QStringLiteral("IT"), tr("Italy")}, {QStringLiteral("CA"), tr("Canada")}, {QStringLiteral("AU"), tr("Australia")},
        {QStringLiteral("TH"), tr("Thailand")}};
    QVariantList options;
    for (const QString &code : codes) options.append(option(code, names.value(code, code)));
    return options;
}

QVariantList Provider::languageOptions(const QStringList &codes) {
    QVariantList options;
    for (const QString &code : codes) {
        // TMDB writes Cantonese as cn
        QString name = QLocale(code == QLatin1String("cn") ? QStringLiteral("yue") : code).nativeLanguageName();
        if (!name.isEmpty()) name[0] = name[0].toUpper();
        options.append(option(code, name.isEmpty() ? code : name));
    }
    return options;
}

QString Provider::languageName(const QString &code) {
    const QHash<QString, QString> names{
        {QStringLiteral("en"), tr("English")}, {QStringLiteral("ja"), tr("Japanese")}, {QStringLiteral("ko"), tr("Korean")},
        {QStringLiteral("zh"), tr("Chinese")}, {QStringLiteral("cn"), tr("Cantonese")}, {QStringLiteral("fr"), tr("French")},
        {QStringLiteral("es"), tr("Spanish")}, {QStringLiteral("de"), tr("German")}, {QStringLiteral("it"), tr("Italian")},
        {QStringLiteral("hi"), tr("Hindi")}, {QStringLiteral("th"), tr("Thai")}, {QStringLiteral("pt"), tr("Portuguese")}};
    if (const QString name = names.value(code); !name.isEmpty()) return name;
    const QVariantList native = languageOptions({code});
    return native.isEmpty() ? code : native.first().toMap().value("label").toString();
}

QString Provider::isoDates(const QString &text) {
    static const QRegularExpression date(QStringLiteral(R"(\b([A-Z][a-z]{2})[a-z]*\.? (\d{1,2}), (\d{4})\b)"));
    QString out;
    qsizetype from = 0;
    for (auto it = date.globalMatch(text); it.hasNext();) {
        const QRegularExpressionMatch m = it.next();
        const QDate day = QLocale::c().toDate(m.captured(1) + QLatin1Char(' ') + m.captured(2) + QLatin1Char(' ') + m.captured(3),
                                              QStringLiteral("MMM d yyyy"));
        out += text.mid(from, m.capturedStart() - from) + (day.isValid() ? day.toString(Qt::ISODate) : m.captured());
        from = m.capturedEnd();
    }
    return out + text.mid(from);
}

Client::Response Provider::getOrThrow(Client *client, const QString &session, const QString &header,
                                      const QString &url, const QMap<QString, QString> &headers, bool endAt404) {
    Client scoped = client->withSession(session);
    const auto response = scoped.get(url, headers);
    if (client->isCancelled() || (endAt404 && response.code == 404)) return {};
    if (response.code >= 200 && response.code < 300 && response.error.isEmpty()) return response;
    logWarn() << header << url << "returned" << response.code << response.error
              << response.body.left(160).simplified();
    const QString host = QUrl(url).host();
    throw AppException(response.error.isEmpty() ? Client::httpMessage(response.code, host) : response.error, header);
}

QString Provider::countText(qint64 count, const QString &language) {
    if (count < 0) return {};
    if (language.startsWith(QLatin1String("zh"))) {
        if (count < 10000) return QString::number(count);
        qint64 tenths = (count + 500) / 1000;  // tenths of 万, rounded half up
        if (tenths < 100000) return QStringLiteral("%1.%2万").arg(tenths / 10).arg(tenths % 10);
        tenths = (count + 5000000) / 10000000;
        return QStringLiteral("%1.%2亿").arg(tenths / 10).arg(tenths % 10);
    }
    // a decimal only under ten of a unit: 1.2K, 12K, 123K, 1M
    double value = double(count);
    int unit = -1;
    while (value >= 999.5 && unit < 2) {
        value /= 1000;
        ++unit;
    }
    if (unit < 0) return QString::number(count);
    QString number = value < 9.95 ? QString::number(value, 'f', 1) : QString::number(qRound64(value));
    if (number.endsWith(QLatin1String(".0"))) number.chop(2);
    return number + QLatin1Char("KMB"[unit]);
}

QString Provider::agoText(qint64 at, qint64 now, const QString &language) {
    if (at <= 0) return {};
    const qint64 age = qMax<qint64>(0, now - at);
    if (language.startsWith(QLatin1String("zh"))) {
        if (age < 60) return QStringLiteral("刚刚");
        if (age < 3600) return QStringLiteral("%1分钟前").arg(age / 60);
        if (age < 86400) return QStringLiteral("%1小时前").arg(age / 3600);
        if (age < 7 * 86400) return QStringLiteral("%1天前").arg(age / 86400);
        return QDateTime::fromSecsSinceEpoch(at).toString(QStringLiteral("yyyy-MM-dd"));
    }
    const auto ago = [](qint64 n, const char *one, const char *many) {
        return n == 1 ? QString::fromLatin1(one) : QString::fromLatin1(many).arg(n);
    };
    if (age < 60) return QStringLiteral("just now");
    if (age < 3600) return ago(age / 60, "1 minute ago", "%1 minutes ago");
    if (age < 86400) return ago(age / 3600, "1 hour ago", "%1 hours ago");
    if (age < 7 * 86400) return ago(age / 86400, "1 day ago", "%1 days ago");
    return QLocale(QLocale::English).toString(QDateTime::fromSecsSinceEpoch(at).date(), QStringLiteral("d MMM yyyy"));
}

std::pair<qint64, qint64> Provider::timeRange(const QString &value) {
    bool ok = false;
    if (const int days = value.toInt(&ok); ok && days > 0)
        return {QDateTime::currentSecsSinceEpoch() - qint64(days) * 86400, 0};
    const QStringList ends = value.split(QLatin1Char(','));
    const auto day = [&ends](int at) { return at < ends.size() ? QDate::fromString(ends.at(at).trimmed(), Qt::ISODate) : QDate(); };
    const QDate from = day(0), to = day(1);
    return {from.isValid() ? from.startOfDay().toSecsSinceEpoch() : 0, to.isValid() ? to.endOfDay().toSecsSinceEpoch() : 0};
}

QString Provider::decodeEntities(QString text) {
    static const QRegularExpression numeric(QStringLiteral("&#(x?)([0-9a-fA-F]+);"));
    for (auto match = numeric.match(text); match.hasMatch(); match = numeric.match(text, match.capturedStart() + 1)) {
        bool ok = false;
        const uint code = match.captured(2).toUInt(&ok, match.captured(1).isEmpty() ? 10 : 16);
        if (ok && code > 0 && code <= 0x10FFFF) {
            const char32_t point = code;
            text.replace(match.capturedStart(), match.capturedLength(), QString::fromUcs4(&point, 1));
        }
    }
    return text.replace(QLatin1String("&nbsp;"), QLatin1String(" ")).replace(QLatin1String("&lt;"), QLatin1String("<"))
        .replace(QLatin1String("&gt;"), QLatin1String(">")).replace(QLatin1String("&quot;"), QLatin1String("\""))
        .replace(QLatin1String("&#39;"), QLatin1String("'")).replace(QLatin1String("&apos;"), QLatin1String("'"))
        .replace(QLatin1String("&amp;"), QLatin1String("&"));
}

void readCommentHtml(Comment &comment, const QString &html, const QUrl &page) {
    static const QRegularExpression image(QStringLiteral(R"(<img\b[^>]*>)"), QRegularExpression::CaseInsensitiveOption);
    static const QRegularExpression source(QStringLiteral(R"(\bsrc\s*=\s*["']([^"']+)["'])"),
                                           QRegularExpression::CaseInsensitiveOption);
    static const QRegularExpression emote(QStringLiteral(R"(\bclass\s*=\s*["'][^"']*(face|emo|sticker))"),
                                          QRegularExpression::CaseInsensitiveOption);
    static const QRegularExpression space(QStringLiteral("\\s+"));
    static const QRegularExpression lineEnd(QStringLiteral(R"(<br\s*/?>|</p>|</div>)"), QRegularExpression::CaseInsensitiveOption);
    static const QRegularExpression tag(QStringLiteral("<[^>]*>"));
    static const QRegularExpression lineSpace(QStringLiteral(" *\n *"));
    static const QRegularExpression blankLines(QStringLiteral("\n{3,}"));
    QString text = QString(html).replace(space, QStringLiteral(" "));
    QString kept;
    qsizetype from = 0;
    for (auto it = image.globalMatch(text); it.hasNext();) {
        const auto match = it.next();
        kept += QStringView(text).mid(from, match.capturedStart() - from);
        from = match.capturedEnd();
        const QString found = Provider::decodeEntities(source.match(match.captured()).captured(1));
        const QUrl url = page.resolved(QUrl(found));
        if (found.isEmpty() || !webAddress(url)) continue;
        const QString src = url.toString();
        if (!emote.match(match.captured()).hasMatch()) { comment.pictures.append(src); continue; }
        QString key = comment.emotes.key(src);
        if (key.isEmpty()) comment.emotes.insert(key = QStringLiteral("[e%1]").arg(comment.emotes.size() + 1), src);
        kept += key;
    }
    kept += QStringView(text).mid(from);
    kept.replace(lineEnd, QStringLiteral("\n")).remove(tag);
    comment.text = Provider::decodeEntities(kept).replace(lineSpace, QStringLiteral("\n")).replace(blankLines, QStringLiteral("\n\n")).trimmed();
}
