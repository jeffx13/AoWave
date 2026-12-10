#include "library/mangayomisync.h"
#include "app/logger.h"
#include "app/settings.h"
#include "library/library.h"
#include "library/store.h"
#include "providers/provider.h"
#include "system/platform.h"
#include <QDateTime>
#include <QEventLoop>
#include <QJsonDocument>
#include <QNetworkAccessManager>
#include <QNetworkReply>
#include <QRandomGenerator>
#include <QScopedValueRollback>
#include <QSqlError>
#include <QSqlQuery>
#include <QSslConfiguration>
#include <QSysInfo>
#include <QUrlQuery>
#include <algorithm>

namespace {

const QString kHubKey = QStringLiteral("mangayomisync/hub");
const QString kPinKey = QStringLiteral("mangayomisync/pin");
const QString kIdentityKey = QStringLiteral("mangayomisync/identityEnc");
// on disk while a copy read back can be undone, since AoWave may end without a word
const QString kMergeKey = QStringLiteral("mangayomisync/mergeAtStart");
const QString kSyncPath = QStringLiteral("/api/sync/v1");
// the most rows of one kind a request may carry, as the hub takes them
constexpr int kMaxRows = 5000;
// the longest link, cover or episode url the hub takes
constexpr int kMaxText = 65536;
constexpr int kPeriodMs = 15 * 60 * 1000;
constexpr int kRetryMinutes[] = {1, 5, 15};

const QString kCategories = QStringLiteral("categories");
const QString kManga = QStringLiteral("manga");
const QString kChapters = QStringLiteral("chapters");
const QString kHistories = QStringLiteral("histories");
// the hub needs a row's parent first
const QStringList kEntities{kCategories, kManga, kChapters, kHistories};
const QString kAnime = QStringLiteral("ANIME");

// Library::LibraryType's order
const QStringList kLists{QStringLiteral("Watching"), QStringLiteral("Planned"), QStringLiteral("Paused"),
                         QStringLiteral("Dropped"), QStringLiteral("Completed")};

struct Extension { QString provider, name, lang; };
// dev/mangayomi's extensions, by the names the app finds a title's source by
const QList<Extension> &sources() {
    static const QList<Extension> list{
        {QStringLiteral("爱壹帆"), QStringLiteral("爱壹帆 iyf.tv"), QStringLiteral("zh")},
        {QStringLiteral("哔哩哔哩"), QStringLiteral("哔哩哔哩"), QStringLiteral("zh")},
        {QStringLiteral("OleVod"), QStringLiteral("OleVod 欧乐影院"), QStringLiteral("zh")},
        {QStringLiteral("Duboku"), QStringLiteral("Duboku 独播库"), QStringLiteral("zh")},
        {QStringLiteral("Anikoto"), QStringLiteral("Anikoto"), QStringLiteral("en")},
        {QStringLiteral("AnimePahe"), QStringLiteral("AnimePahe"), QStringLiteral("en")},
        {QStringLiteral("AllAnime"), QStringLiteral("AllAnime"), QStringLiteral("en")},
        {QStringLiteral("P-Stream"), QStringLiteral("P-Stream"), QStringLiteral("en")},
    };
    return list;
}

const Extension *byProvider(const QString &provider) {
    for (const Extension &source : sources())
        if (source.provider == provider) return &source;
    return nullptr;
}

const Extension *siteOf(const QJsonObject &manga) {
    const QString name = manga.value(QLatin1String("source")).toString();
    for (const Extension &source : sources())
        if (source.name == name) return &source;
    return nullptr;
}

// the extension's url drops AnimePahe's leading slash and keeps two of Bilibili's four fields
QString wireUrl(const QString &provider, const QString &link) {
    if (provider == QLatin1String("AnimePahe")) return link.startsWith(QLatin1Char('/')) ? link.mid(1) : link;
    if (provider == QStringLiteral("哔哩哔哩")) return link.section(QLatin1Char('&'), 0, 1);
    return link;
}

QString mapKey(const QString &entity, const QString &key) { return entity + QLatin1Char('\n') + key; }
QString idKey(const QString &entity, qint64 id) { return entity + QLatin1Char('\n') + QString::number(id); }
QString chapterKey(const QString &show, const QString &url) { return show + QChar(0x1f) + url; }

// ids as the app makes them, positive and below 2^52, never 0
qint64 newId() {
    const qint64 id = qint64(QRandomGenerator::system()->generate64() & 0xFFFFFFFFFFFFFull);
    return id ? id : 1;
}

qint64 now() { return QDateTime::currentMSecsSinceEpoch(); }

QJsonObject parsed(const QString &json) { return QJsonDocument::fromJson(json.toUtf8()).object(); }
QString compact(const QJsonObject &object) {
    return QString::fromUtf8(QJsonDocument(object).toJson(QJsonDocument::Compact));
}

// fraction is -1 without a length; touched if that device ever marked, unmarked or played it
struct EpisodeState { bool read = false; double fraction = -1; double seconds = 0; bool touched = false; };
EpisodeState stateOf(const QJsonObject &chapter) {
    EpisodeState state;
    state.read = chapter.value(QLatin1String("isRead")).toBool();
    // "1" stands for a mark or an unmark with no position; a list refresh there leaves it empty
    const QString page = chapter.value(QLatin1String("lastPageRead")).toString();
    state.touched = !page.isEmpty();
    const qint64 position = page.toLongLong();
    const qint64 length = chapter.value(QLatin1String("duration")).toInteger();
    if (length > 0) state.seconds = double(length) / 1000.0;
    if (position >= 1000 && length > 0) state.fraction = std::clamp(double(position) / double(length), 0.0, 1.0);
    return state;
}

// the phone sorts Last watched by it, so a play here moves it up
bool raiseLastRead(qint64 played, QJsonObject &wire) {
    if (wire.value(QLatin1String("lastRead")).toInteger() >= played) return false;
    wire.insert(QStringLiteral("lastRead"), played);
    return true;
}

// never sent; holds the list a change here replaced (-1 none) and when, until a copy returns
const QString kChangedHere = QStringLiteral("aowaveChangedHere");
// how long after a change here a play or a refresh there may save back the list it replaced
constexpr qint64 kResavedMs = 3 * 86'400'000LL;

// a move or removal changes only the library; a play or refresh saves that device's old one
bool onlyLibraryChanged(const QJsonObject &theirs, const QJsonObject &agreed) {
    if (theirs.value(QLatin1String("lastRead")).toInteger() != agreed.value(QLatin1String("lastRead")).toInteger())
        return false;
    for (const char *name : {"imageUrl", "name", "author", "artist", "status", "description", "genre"}) {
        const QJsonValue was = agreed.value(QLatin1String(name));
        // one the agreed copy lacks comes back as that app's default
        if (!was.isNull() && !was.isUndefined() && theirs.value(QLatin1String(name)) != was) return false;
    }
    return true;
}

// a change made here since agreeing; an episode the place left only loses its position
bool changedHere(const QString &entity, const QJsonObject &fields, const QJsonObject &base) {
    if (fields == base) return false;
    if (entity != kChapters || fields.contains(QLatin1String("position"))) return true;
    QJsonObject was = base;
    was.remove(QStringLiteral("position"));
    was.remove(QStringLiteral("duration"));
    return fields != was;
}

using Store::prepared;

// a name until the app lists the show itself
QString episodeName(const QString &seasonNumber) {
    const QString number = seasonNumber.section(QLatin1Char(':'), 1);
    return number.isEmpty() ? QStringLiteral("Episode") : QStringLiteral("Episode %1").arg(number);
}


}

MangayomiSync::MangayomiSync(Library &library, QObject *parent) : QObject(parent), m_library(library) {
    m_hub = Settings::instance().value(kHubKey).toString();
    // the pin is checked in the TLS handshake, so a hub without TLS is none
    if (QUrl(m_hub).scheme() != QLatin1String("https")) m_hub.clear();
    m_pin = Settings::instance().value(kPinKey).toString().toLatin1();
    m_timer.setSingleShot(true);
    connect(&m_timer, &QTimer::timeout, this, &MangayomiSync::run);
    for (auto signal : {&Library::libraryChanged, &Library::marksChanged})
        connect(&library, signal, this, [this] {
            if (!m_applying) requestSync();
        });
    connect(&library, &Library::progressRestoring, this, &MangayomiSync::onRestoring);
    if (Settings::instance().value(kMergeKey).toBool()) forget();
    requestSync();
}

void MangayomiSync::hold() {
    if (m_holds++ > 0) return;
    if (paired()) {
        Settings::instance().setValue(kMergeKey, true);
        Settings::instance().syncFile();
    }
    m_timer.stop();
    // an answer on its way belongs to what was there before
    ++m_generation;
    if (std::exchange(m_running, false)) emit changed();
}

void MangayomiSync::release(bool merge) {
    m_mergeLater = m_mergeLater || merge;
    if (--m_holds > 0) return;
    Settings::instance().remove(kMergeKey);
    if (std::exchange(m_mergeLater, false) && paired()) {
        forget();
        emit changed();
    } else if (!m_pendingShows.isEmpty()) {
        // a list opened meanwhile takes the marks that waited for it
        m_library.rereadLists(m_pendingShows.values());
    }
    requestSync(0);
}

void MangayomiSync::requestSync(int delayMs) {
    if (!paired() || m_holds > 0) return;
    if (m_running) {
        m_again = true;
        return;
    }
    // while the hub fails, a change here waits out the backoff; Sync now still goes at once
    if (m_failures > 0 && delayMs > 0) delayMs = std::max(delayMs, kRetryMinutes[std::min(m_failures, 3) - 1] * 60'000);
    const qint64 due = now() + delayMs;
    if (m_timer.isActive() && m_due <= due) return;
    m_due = due;
    m_soon = delayMs <= 5000;
    m_timer.start(delayMs);
}

void MangayomiSync::syncIfStale() {
    // a run due in seconds brings it anyway, and a failing hub keeps its backoff
    if (!paired() || m_holds > 0 || m_running || m_failures > 0 || (m_timer.isActive() && m_soon) || now() - m_lastSync < staleMs)
        return;
    m_timer.stop();
    run();
}

void MangayomiSync::flush() {
    // the Undo ends with the app, and the next start merges
    if (m_holds > 0 && paired()) {
        forget();
        return;
    }
    if (!paired() || !(m_running || (m_timer.isActive() && m_soon))) return;
    QEventLoop loop;
    connect(this, &MangayomiSync::finished, &loop, &QEventLoop::quit);
    QTimer::singleShot(5000, &loop, &QEventLoop::quit);
    if (!m_running) {
        m_timer.stop();
        run();
    }
    if (m_running) loop.exec();
}

bool MangayomiSync::loadIdentity() {
    const QString plain = Platform::unprotect(Settings::instance().value(kIdentityKey).toString());
    m_certificate = QSslCertificate(QByteArray::fromBase64(plain.section(QLatin1Char('\n'), 0, 0).toLatin1()), QSsl::Der);
    m_key = QSslKey(QByteArray::fromBase64(plain.section(QLatin1Char('\n'), 1, 1).toLatin1()), QSsl::Rsa, QSsl::Der,
                    QSsl::PrivateKey);
    return !m_certificate.isNull() && !m_key.isNull();
}

void MangayomiSync::post(const QString &base, const QByteArray &pin, const QString &path, const QByteArray &body,
                         const QByteArray &code, const Reply &reply) {
    if (m_transport) {
        m_transport(path, body, code, reply);
        return;
    }
    if (!m_nam) m_nam = new QNetworkAccessManager(this);
    QNetworkRequest request(QUrl(base + path));
    QSslConfiguration tls = QSslConfiguration::defaultConfiguration();
    tls.setProtocol(QSsl::TlsV1_3);
    // the hub's certificate is self-signed, so the pin below stands for it
    tls.setPeerVerifyMode(QSslSocket::VerifyNone);
    tls.setLocalCertificate(m_certificate);
    tls.setPrivateKey(m_key);
    request.setSslConfiguration(tls);
    request.setAttribute(QNetworkRequest::Http2AllowedAttribute, false);
    // the hub holds a pairing request until it is allowed there, up to 115 s
    request.setTransferTimeout(code.isEmpty() ? 60'000 : 120'000);
    request.setHeader(QNetworkRequest::ContentTypeHeader,
                      code.isEmpty() ? QByteArray("application/json") : QByteArray("text/plain; charset=utf-8"));
    if (!code.isEmpty()) request.setRawHeader("x-pairing-code", code);
    QNetworkReply *answer = m_nam->post(request, body);
    // before anything is sent on the connection
    connect(answer, &QNetworkReply::encrypted, answer, [answer, pin] {
        const QByteArray seen = answer->sslConfiguration().peerCertificate().digest(QCryptographicHash::Sha256).toHex();
        if (seen.compare(pin, Qt::CaseInsensitive) == 0) return;
        answer->setProperty("pinMismatch", true);
        answer->abort();
    });
    connect(answer, &QNetworkReply::finished, this, [answer, reply] {
        answer->deleteLater();
        if (answer->property("pinMismatch").toBool()) {
            reply(-2, {});
            return;
        }
        const int status = answer->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt();
        if (!status) logWarn() << "Sync" << answer->errorString();
        reply(status ? status : -1, answer->readAll());
    });
}

void MangayomiSync::pair(const QString &invite) {
    const QUrl link(invite.trimmed());
    const QUrlQuery query(link);
    QStringList hubs = query.allQueryItemValues(QStringLiteral("u"), QUrl::FullyDecoded);
    hubs.removeIf([](const QString &hub) { return QUrl(hub).scheme() != QLatin1String("https"); });
    const QByteArray pin = query.queryItemValue(QStringLiteral("f")).toLatin1();
    const QByteArray code = query.queryItemValue(QStringLiteral("c"), QUrl::FullyDecoded).toLatin1();
    if (link.scheme() != QLatin1String("mangayomi-sync") || hubs.isEmpty() || pin.size() != 64 || code.isEmpty()) {
        emit pairFinished(false, tr("This is not a pairing link. Copy it again from the hub."));
        return;
    }
    if (!m_transport && !loadIdentity()) {
        const Platform::Identity made = Platform::makeIdentity(QStringLiteral("AoWave"));
        if (!made.certificate.isEmpty())
            Settings::instance().setValue(kIdentityKey, Platform::protect(QString::fromLatin1(
                                                            made.certificate.toBase64() + '\n' + made.key.toBase64())));
        if (made.certificate.isEmpty() || !loadIdentity()) {
            emit pairFinished(false, tr("Could not make AoWave's key."));
            return;
        }
    }
    tryPair(hubs, 0, pin, code, ++m_pairing);
}

void MangayomiSync::cancelPairing() {
    ++m_pairing;
    // or the hub would still let in the pairing request waiting there
    if (m_nam && !paired()) {
        m_nam->deleteLater();
        m_nam = nullptr;
    }
}

void MangayomiSync::tryPair(const QStringList &hubs, int at, const QByteArray &pin, const QByteArray &code, quint64 pairing) {
    const QByteArray name = QStringLiteral("AoWave on %1").arg(QSysInfo::machineHostName()).toUtf8().left(200);
    post(hubs[at], pin, QStringLiteral("/pair"), name, code, [=, this](int status, const QByteArray &) {
        if (pairing != m_pairing) return;
        if (status == 200) {
            // another hub's ids mean nothing to this one
            forget();
            Settings::instance().setValue(kHubKey, hubs[at]);
            Settings::instance().setValue(kPinKey, QString::fromLatin1(pin));
            m_hub = hubs[at];
            m_pin = pin;
            if (!m_transport) loadIdentity();
            logInfo() << "Sync" << "paired with" << m_hub;
            emit changed();
            emit pairFinished(true, tr("Paired with the hub at %1.").arg(QUrl(m_hub).host()));
            requestSync(0);
        } else if (status == 401) {
            emit pairFinished(false, tr("The pairing code is wrong. Copy the link from the hub again."));
        } else if (status == 403) {
            // pairing closed or used, or AoWave refused or not allowed in time
            emit pairFinished(false, tr("The hub did not let AoWave in. Open pairing on the hub, then allow AoWave."));
        } else if (status == -2) {
            emit pairFinished(false, tr("The hub's certificate does not match the link."));
        } else if (at + 1 < hubs.size()) {
            tryPair(hubs, at + 1, pin, code, pairing);
        } else {
            emit pairFinished(false, tr("The hub did not respond."));
        }
    });
}

void MangayomiSync::unpair() {
    for (const QString &key : {kHubKey, kPinKey, kIdentityKey}) Settings::instance().remove(key);
    m_hub.clear();
    m_pin.clear();
    m_certificate = QSslCertificate();
    m_key = QSslKey();
    // Qt reuses a kept-alive connection whatever client certificate it was made with
    if (m_nam) m_nam->deleteLater();
    m_nam = nullptr;
    forget();
    emit changed();
}

void MangayomiSync::forget() {
    Settings::instance().remove(kMergeKey);
    m_timer.stop();
    ++m_generation;
    m_running = m_again = false;
    QSqlQuery rows(m_library.database());
    if (!rows.exec(QStringLiteral("DELETE FROM mangayomi_rows")))
        logError() << "Sync" << "Could not clear the sync state:" << rows.lastError().text();
    m_rows.clear();
    m_byId.clear();
    m_dirty.clear();
    m_dropped.clear();
    m_pendingShows.clear();
    m_unanswered.clear();
    m_loaded = true;
    m_since = 0;
    m_error.clear();
    m_lastSync = 0;
    m_failures = 0;
    m_shows = 0;
}

void MangayomiSync::run() {
    if (!paired() || m_running || m_holds > 0) return;
    if (!m_transport && m_certificate.isNull() && !loadIdentity()) {
        finish(tr("AoWave's key is missing. Pair again in Settings > Accounts."));
        return;
    }
    if (!loadRows()) {
        finish(tr("Could not read the library."));
        return;
    }
    m_running = true;
    m_again = false;
    m_soon = false;
    m_first = m_since == 0;
    m_phase = Phase::Pull;
    m_cursors = {};
    m_pulled.clear();
    m_tombstones.clear();
    m_queue.clear();
    m_inFlight.clear();
    emit changed();
    send({});
}

void MangayomiSync::send(const QJsonObject &rows) {
    QJsonObject request = rows;
    request.insert(QStringLiteral("since"), m_since);
    if (!m_cursors.isEmpty()) request.insert(QStringLiteral("cursors"), m_cursors);
    post(m_hub, m_pin, kSyncPath, QJsonDocument(request).toJson(QJsonDocument::Compact), {},
         [this, generation = m_generation](int status, const QByteArray &body) {
             if (generation == m_generation) onAnswer(status, body);
         });
}

void MangayomiSync::onAnswer(int status, const QByteArray &body) {
    if (status != 200) {
        const QString refused = QJsonDocument::fromJson(body).object().value(QLatin1String("error")).toString();
        finish(status == -2 ? tr("The hub's certificate changed. Pair again in Settings > Accounts.")
               : status == 401 || status == 403 ? tr("The hub no longer knows AoWave. Pair again in Settings > Accounts.")
               : status == 400 ? tr("The hub refused a change (%1).").arg(refused)
               : status < 0 ? tr("The hub did not respond.")
                            : tr("The hub answered with error %1.").arg(status));
        return;
    }
    const QJsonObject answer = QJsonDocument::fromJson(body).object();

    if (!m_inFlight.isEmpty()) {
        // what the hub took is agreed now, under the id it already had for the same title or episode
        const QJsonObject mangaRemap = answer.value(QLatin1String("mangaClientIdRemap")).toObject();
        const QJsonObject chapterRemap = answer.value(QLatin1String("chapterClientIdRemap")).toObject();
        for (const auto &[local, wire] : std::as_const(m_inFlight)) {
            Row *sent = row(local.entity, local.key);
            if (!sent) continue;
            const QJsonObject remap = local.entity == kManga ? mangaRemap
                                      : local.entity == kChapters ? chapterRemap : QJsonObject();
            QJsonObject agreed = wire;
            if (const QJsonValue to = remap.value(QString::number(sent->id)); to.isDouble()) {
                setId(*sent, to.toInteger());
                agreed.insert(QStringLiteral("clientId"), sent->id);
            }
            agree(*sent, local, agreed);
        }
        m_inFlight.clear();
        if (!mangaRemap.isEmpty() || !chapterRemap.isEmpty())
            for (Row &other : m_rows)
                for (const auto &[field, remap] : {std::pair{QStringLiteral("mangaClientId"), mangaRemap},
                                                   std::pair{QStringLiteral("chapterClientId"), chapterRemap}})
                    if (const QJsonValue to = remap.value(QString::number(other.json.value(field).toInteger()));
                        other.json.contains(field) && to.isDouble()) {
                        other.json.insert(field, to.toInteger());
                        touch(other);
                    }
    }

    for (const QString &entity : kEntities)
        for (const QJsonValue &value : answer.value(entity).toArray()) m_pulled[entity].append(value);
    const QJsonObject tombstones = answer.value(QLatin1String("tombstones")).toObject();
    for (auto it = tombstones.begin(); it != tombstones.end(); ++it)
        for (const QJsonValue &id : it.value().toArray()) m_tombstones[it.key()].append(id.toInteger());

    if (answer.value(QLatin1String("hasMore")).toBool()) {
        m_cursors = answer.value(QLatin1String("cursors")).toObject();
        send({});
        return;
    }
    m_cursors = {};
    if (!applyPulled(answer.value(QLatin1String("syncedAt")).toInteger())) {
        finish(tr("Could not save what the hub sent."));
        return;
    }
    if (m_phase == Phase::Pull) startPush();
    else if (std::any_of(m_queue.cbegin(), m_queue.cend(), [](const auto &rows) { return !rows.isEmpty(); })) sendChunk();
    else finish();
}

// a title remembers a list change made here until a copy of it comes back
void MangayomiSync::agree(Row &sent, const Local &local, QJsonObject wire) {
    if (local.entity == kManga) {
        const int was = sent.json.isEmpty() ? -1 : listOf(sent.json);
        if (listOf(wire) != was)
            wire.insert(kChangedHere, QJsonObject{{QStringLiteral("was"), was},
                                                  {QStringLiteral("at"), wire.value(QLatin1String("updatedAt"))}});
        else if (sent.json.contains(kChangedHere))
            wire.insert(kChangedHere, sent.json.value(kChangedHere));
    }
    sent.json = wire;
    sent.updatedAt = wire.value(QLatin1String("updatedAt")).toInteger();
    sent.base = local.fields;
    touch(sent);
}

void MangayomiSync::startPush() {
    m_phase = Phase::Push;
    const qint64 stamp = now();
    bool libraryRead = false;
    const QList<Local> all = locals({}, &libraryRead);
    // every title would go out as removed from the library
    if (!libraryRead) {
        finish(tr("Could not read the library."));
        return;
    }
    m_shows = int(std::count_if(all.cbegin(), all.cend(), [](const Local &local) {
        return local.entity == kManga && local.fields.value(QLatin1String("favorite")).toBool();
    }));
    for (const Local &local : all) {
        Row *known = row(local.entity, local.key);
        // a row sent before whose answer never came keeps its id
        const bool fresh = !known || known->json.isEmpty();
        QJsonObject wire = fresh ? local.create : known->json;
        wire.remove(kChangedHere);
        const bool raised = local.entity == kManga
                            && raiseLastRead(local.create.value(QLatin1String("lastRead")).toInteger(), wire);
        const bool changed = fresh || changedHere(local.entity, local.fields, known->base);
        if (!changed && !raised) {
            // the place moved off an episode, whose position the hub keeps
            if (local.fields != known->base) {
                known->base = local.fields;
                touch(*known);
            }
            continue;
        }
        Row &target = known ? *known : add(local.entity, local.show, local.key, newId());
        const QJsonObject &fields = local.fields;
        const bool favorite = fields.value(QLatin1String("favorite")).toBool();
        // a send with no change made here gives way to another device's change, even one arriving later
        const bool quiet = !changed || (fresh && local.entity == kManga && !favorite);
        if (local.entity == kManga) {
            // only the five lists here change; the phone app's other categories stay
            QJsonArray categories;
            for (const QJsonValue &id : wire.value(QLatin1String("categoryClientIds")).toArray())
                if (const Row *category = rowById(kCategories, id.toInteger()); !category) categories.append(id);
            if (const Row *list = row(kCategories, fields.value(QLatin1String("list")).toString()); favorite && list)
                categories.append(list->id);
            // the day added tells which library entry a later change there speaks of
            if (changed && favorite && (!wire.value(QLatin1String("favorite")).toBool()
                                        || wire.value(QLatin1String("dateAdded")).toInteger() <= 0))
                wire.insert(QStringLiteral("dateAdded"), stamp);
            if (favorite && !fresh && !known->base.value(QLatin1String("favorite")).toBool()) repend(local.show);
            wire.insert(QStringLiteral("favorite"), favorite);
            wire.insert(QStringLiteral("categoryClientIds"), categories);
        } else if (local.entity == kChapters) {
            const Row *manga = row(kManga, local.show);
            if (!manga) continue;
            wire.insert(QStringLiteral("mangaClientId"), manga->id);
            const bool read = fields.value(QLatin1String("read")).toBool();
            // an unmark starts the episode over, as one on the phone does, which resumes an unwatched one
            if (!read && wire.value(QLatin1String("isRead")).toBool() && !fields.contains(QLatin1String("position")))
                wire.insert(QStringLiteral("lastPageRead"), QStringLiteral("1"));
            wire.insert(QStringLiteral("isRead"), read);
            if (fields.contains(QLatin1String("position"))) {
                wire.insert(QStringLiteral("lastPageRead"),
                            QString::number(fields.value(QLatin1String("position")).toInteger()));
                wire.insert(QStringLiteral("duration"), fields.value(QLatin1String("duration")).toInteger());
            }
        } else if (local.entity == kHistories) {
            const Row *manga = row(kManga, local.show);
            const Row *chapter = row(kChapters, chapterKey(local.show, fields.value(QLatin1String("chapter")).toString()));
            if (!manga || !chapter) continue;
            wire.insert(QStringLiteral("mangaClientId"), manga->id);
            wire.insert(QStringLiteral("chapterClientId"), chapter->id);
            wire.insert(QStringLiteral("date"), fields.value(QLatin1String("date")).toInteger());
        }
        wire.insert(QStringLiteral("clientId"), target.id);
        wire.insert(QStringLiteral("updatedAt"), !quiet ? std::max(stamp, target.updatedAt + 1)
                                                 : fresh ? 1 : target.updatedAt + 1);
        m_queue[local.entity].append({local, wire});
    }
    if (std::all_of(m_queue.cbegin(), m_queue.cend(), [](const auto &rows) { return rows.isEmpty(); })) {
        finish();
        return;
    }
    sendChunk();
}

void MangayomiSync::sendChunk() {
    QJsonObject rows;
    // a kind waits until the kinds before it are all sent, so every row finds its parent
    bool before = false;
    for (const QString &entity : kEntities) {
        auto &queue = m_queue[entity];
        if (before || queue.isEmpty()) {
            before = before || !queue.isEmpty();
            continue;
        }
        const qsizetype take = std::min<qsizetype>(queue.size(), kMaxRows);
        QJsonArray list;
        for (qsizetype i = 0; i < take; ++i) {
            list.append(queue.at(i).second);
            m_inFlight.append(queue.at(i));
        }
        queue.remove(0, take);
        rows.insert(entity, list);
        before = !queue.isEmpty();
    }
    send(rows);
}

void MangayomiSync::finish(const QString &error) {
    m_running = false;
    m_queue.clear();
    // they come back in the next pull if the hub took them
    if (error.isEmpty()) m_unanswered.clear();
    for (const auto &sent : std::as_const(m_inFlight)) m_unanswered.insert(mapKey(sent.first.entity, sent.first.key), sent);
    m_inFlight.clear();
    m_pulled.clear();
    m_tombstones.clear();
    m_cursors = {};
    if (error.isEmpty()) {
        m_lastSync = now();
        m_error.clear();
        m_failures = 0;
    } else {
        logWarn() << "Sync" << error;
        if (m_failures++ == 0) m_library.addMessage(tr("Mangayomi sync"), error);
        m_error = error;
    }
    emit changed();
    emit finished(error.isEmpty());
    requestSync(m_again || m_failures ? 5000 : kPeriodMs);
}

bool MangayomiSync::loadRows() {
    if (m_loaded) return true;
    QSqlQuery query(m_library.database());
    // no rows would read as a first sync, sending every title out again under new ids
    if (!query.exec(QStringLiteral("SELECT entity, client_id, show, key, json, base, updated_at, pending "
                                   "FROM mangayomi_rows"))) {
        logError() << "Sync" << "Could not read the sync state:" << query.lastError().text();
        return false;
    }
    m_loaded = true;
    while (query.next()) {
        const QString entity = query.value(0).toString();
        if (entity == QLatin1String("since")) {
            m_since = query.value(4).toString().toLongLong();
            continue;
        }
        Row &added = add(entity, query.value(2).toString(), query.value(3).toString(), query.value(1).toLongLong());
        added.json = parsed(query.value(4).toString());
        added.base = parsed(query.value(5).toString());
        added.updatedAt = query.value(6).toLongLong();
        added.pending = query.value(7).toBool();
        if (added.pending) m_pendingShows.insert(added.show);
    }
    return true;
}

bool MangayomiSync::persist() {
    QSqlDatabase db = m_library.database();
    m_failed = false;
    const bool atomic = db.transaction();
    saveRows();
    if (m_failed || (atomic && !db.commit())) {
        logError() << "Sync" << "Could not save the sync state:" << db.lastError().text();
        if (atomic) db.rollback();
        return false;
    }
    m_dirty.clear();
    m_dropped.clear();
    return true;
}

// writes the rows changed since the last save; the caller commits
void MangayomiSync::saveRows() {
    QSqlDatabase db = m_library.database();
    QSqlQuery drop = prepared(db, QStringLiteral("DELETE FROM mangayomi_rows WHERE entity = ? AND client_id = ?"));
    for (const auto &[entity, id] : std::as_const(m_dropped)) {
        drop.addBindValue(entity);
        drop.addBindValue(id);
        exec(drop);
    }
    QSqlQuery put = prepared(db, QStringLiteral("INSERT OR REPLACE INTO mangayomi_rows "
                                                "(entity, client_id, show, key, json, base, updated_at, pending) "
                                                "VALUES (?, ?, ?, ?, ?, ?, ?, ?)"));
    for (const QString &key : std::as_const(m_dirty)) {
        const auto it = m_rows.constFind(key);
        // a row made for a send that has not landed waits for its answer
        if (it == m_rows.cend() || it->json.isEmpty()) continue;
        for (const QVariant &bind : QVariantList{it->entity, it->id, it->show, it->key, compact(it->json),
                                                 compact(it->base), it->updatedAt, it->pending})
            put.addBindValue(bind);
        exec(put);
    }
    QSqlQuery since = prepared(db, QStringLiteral("INSERT OR REPLACE INTO mangayomi_rows (entity, client_id, key, json) "
                                                  "VALUES ('since', 0, '', ?)"), {QString::number(m_since)});
    exec(since);
}

void MangayomiSync::reload() {
    m_rows.clear();
    m_byId.clear();
    m_dirty.clear();
    m_dropped.clear();
    m_pendingShows.clear();
    m_since = 0;
    m_loaded = false;
    loadRows();
}

bool MangayomiSync::exec(QSqlQuery &query) {
    if (query.exec()) return true;
    logError() << "Sync" << query.lastError().text();
    m_failed = true;
    return false;
}

MangayomiSync::Row *MangayomiSync::row(const QString &entity, const QString &key) {
    const auto it = m_rows.find(mapKey(entity, key));
    return it == m_rows.end() ? nullptr : &*it;
}

MangayomiSync::Row *MangayomiSync::rowById(const QString &entity, qint64 id) {
    const QString key = m_byId.value(idKey(entity, id));
    return key.isNull() ? nullptr : row(entity, key);
}

MangayomiSync::Row &MangayomiSync::add(const QString &entity, const QString &show, const QString &key, qint64 id) {
    Row &added = m_rows[mapKey(entity, key)];
    added = Row{entity, show, key, id, {}, {}, 0, false};
    m_byId.insert(idKey(entity, id), key);
    return added;
}

void MangayomiSync::setId(Row &target, qint64 id) {
    if (target.id == id) return;
    m_byId.remove(idKey(target.entity, target.id));
    m_dropped.append({target.entity, target.id});
    target.id = id;
    m_byId.insert(idKey(target.entity, id), target.key);
    touch(target);
}

QList<MangayomiSync::Local> MangayomiSync::locals(const QString &onlyShow, bool *ok) const {
    QList<Local> out;
    const QSqlDatabase db = m_library.database();
    QSqlQuery query(db);
    bool read = true;
    const auto select = [&](const QString &sql) {
        if (query.exec(sql)) return true;
        logError() << "Sync" << "Could not read the library:" << query.lastError().text();
        return read = false;
    };
    if (onlyShow.isEmpty())
        for (int i = 0; i < kLists.size(); ++i)
            out.append({kCategories, {}, kLists[i], {},
                        QJsonObject{{QStringLiteral("name"), kLists[i]}, {QStringLiteral("forItemType"), kAnime},
                                    {QStringLiteral("pos"), i}, {QStringLiteral("hide"), false},
                                    {QStringLiteral("shouldUpdate"), true}}});

    QHash<QString, const Extension *> shows;
    if (select(QStringLiteral("SELECT s.link, s.title, s.cover, s.provider, s.library_type, h.last_played_at "
                              "FROM shows s LEFT JOIN history h ON h.link = s.link UNION ALL "
                              "SELECT link, title, cover, provider, -1, last_played_at FROM history "
                              "WHERE link NOT IN (SELECT link FROM shows)")))
        while (query.next()) {
            const QString link = query.value(0).toString();
            const Extension *source = byProvider(query.value(3).toString());
            if (!source || link.isEmpty() || link.size() > kMaxText || (!onlyShow.isEmpty() && link != onlyShow)
                || shows.contains(link))
                continue;
            shows.insert(link, source);
            const int type = query.value(4).toInt();
            const QString cover = query.value(2).toString();
            out.append({kManga, link, link,
                        QJsonObject{{QStringLiteral("favorite"), type >= 0},
                                    {QStringLiteral("list"), type >= 0 ? kLists.value(type) : QString()}},
                        QJsonObject{{QStringLiteral("source"), source->name},
                                    {QStringLiteral("lang"), source->lang}, {QStringLiteral("link"), link},
                                    {QStringLiteral("itemType"), kAnime},
                                    {QStringLiteral("name"), query.value(1).toString().left(500)},
                                    {QStringLiteral("imageUrl"), cover.isEmpty() || cover.size() > kMaxText
                                                                     ? QJsonValue() : QJsonValue(cover)},
                                    {QStringLiteral("author"), QString()},
                                    {QStringLiteral("status"), QStringLiteral("UNKNOWN")},
                                    {QStringLiteral("genre"), QJsonArray()}, {QStringLiteral("isLocalArchive"), false},
                                    {QStringLiteral("dateAdded"), QJsonValue()},
                                    {QStringLiteral("lastRead"), query.value(5).toLongLong() * 1000}}});
        }

    // a title gone from the library and History here leaves the library on the hub too
    for (auto it = m_rows.lowerBound(mapKey(kManga, {})); it != m_rows.cend() && it->entity == kManga; ++it)
        if (!shows.contains(it->show) && !it->json.isEmpty() && (onlyShow.isEmpty() || it->show == onlyShow)) {
            out.append({kManga, it->show, it->key,
                        QJsonObject{{QStringLiteral("favorite"), false}, {QStringLiteral("list"), QString()}}, {}});
            // its remaining marks go too, as a show forgotten here has them all at zero
            if (const Extension *source = siteOf(it->json)) shows.insert(it->show, source);
        }

    struct Place { int row = -1; qint64 playedAt = 0; double duration = 0; QString title, url; };
    QHash<QString, Place> places;
    if (select(QStringLiteral("SELECT link, last_watched_index, last_played_at, duration, "
                              "CASE WHEN IFNULL(episode_number, -1) < 0 THEN episode_title ELSE '' END FROM history "
                              "WHERE last_watched_index >= 0")))
        while (query.next())
            if (shows.contains(query.value(0).toString()))
                places.insert(query.value(0).toString(),
                              {query.value(1).toInt(), query.value(2).toLongLong(), query.value(3).toDouble(),
                               query.value(4).toString(), {}});

    // a mark parked at a negative row counts last
    const double watched = Settings::instance().watchedPercent();
    QSet<QString> seen;
    if (select(QStringLiteral("SELECT show_link, episode_index, episode_link, episode_number, progress "
                              "FROM episode_progress WHERE episode_link <> '' "
                              "ORDER BY episode_index < 0, show_link, episode_index")))
        while (query.next()) {
            const QString show = query.value(0).toString();
            const Extension *source = shows.value(show);
            if (!source) continue;
            // below zero for one unmarked here
            const double progress = qMax(0.0, query.value(4).toDouble());
            const auto place = places.find(show);
            const bool atPlace = place != places.end() && place->row == query.value(1).toInt();
            const QString url = wireUrl(source->provider, query.value(2).toString());
            const QString key = chapterKey(show, url);
            if (url.size() > kMaxText) continue;
            // one the hub knows goes back unwatched as well
            if (progress <= 0 && !atPlace && !m_rows.contains(mapKey(kChapters, key))) continue;
            if (seen.contains(key)) continue;
            seen.insert(key);
            QJsonObject fields{{QStringLiteral("read"), progress >= watched}};
            QString name = episodeName(query.value(3).toString());
            if (atPlace) {
                // a variety show's episode has no number, only its name
                if (!place->title.isEmpty()) name = place->title.left(500);
                place->url = url;
                if (place->duration > 0) {
                    fields.insert(QStringLiteral("position"), qRound64(progress / 100.0 * place->duration * 1000.0));
                    fields.insert(QStringLiteral("duration"), qRound64(place->duration * 1000.0));
                }
            }
            out.append({kChapters, show, key, fields,
                        QJsonObject{{QStringLiteral("name"), name},
                                    {QStringLiteral("url"), url}, {QStringLiteral("lastPageRead"), QString()},
                                    {QStringLiteral("isFiller"), false},
                                    {QStringLiteral("isBookmarked"), false}}});
        }

    for (auto it = places.cbegin(); it != places.cend(); ++it)
        if (!it->url.isEmpty())
            out.append({kHistories, it.key(), it.key(),
                        QJsonObject{{QStringLiteral("chapter"), it->url}, {QStringLiteral("date"), it->playedAt * 1000}},
                        QJsonObject{{QStringLiteral("itemType"), kAnime}, {QStringLiteral("readingTimeSeconds"), 0}}});
    if (ok) *ok = read;
    return out;
}

void MangayomiSync::rebase(const QSet<QString> &keys, const QString &onlyShow) {
    if (keys.isEmpty()) return;
    QHash<QString, QJsonObject> now;
    bool read = false;
    const QList<Local> all = locals(onlyShow, &read);
    // the rows keep their old base and go out again
    if (!read) return;
    for (const Local &local : all) now.insert(mapKey(local.entity, local.key), local.fields);
    for (const QString &key : keys)
        if (const auto it = m_rows.find(key); it != m_rows.end()) {
            it->base = now.value(key);
            touch(*it);
        }
}

bool MangayomiSync::applyPulled(qint64 syncedAt) {
    // what the hub took stays agreed even if what it sent cannot be written
    if (!persist()) return false;
    m_failed = false;
    QHash<QString, Local> mine;
    // a read that failed would let every pulled row win over changes not sent yet
    const auto readLocals = [&] {
        mine.clear();
        bool read = false;
        for (const Local &local : locals({}, &read)) mine.insert(mapKey(local.entity, local.key), local);
        if (!read) m_failed = true;
    };
    if (!m_tombstones.isEmpty()
        || std::any_of(m_pulled.cbegin(), m_pulled.cend(), [](const QJsonArray &rows) { return !rows.isEmpty(); }))
        readLocals();
    if (m_failed) return false;
    QSet<QString> applied, shows, staleShows;
    bool reset = false, played = false;
    m_crossed.clear();
    QSqlDatabase db = m_library.database();
    QScopedValueRollback applying(m_applying, true);
    const bool atomic = db.transaction();

    // deletions first, so a remade title is new; a show deleted there stays and goes out as new
    const auto dropShows = [&](const QSet<QString> &gone) {
        for (auto it = m_rows.begin(); it != m_rows.end();) {
            if (!gone.contains(it->show)) {
                ++it;
                continue;
            }
            m_dropped.append({it->entity, it->id});
            m_byId.remove(idKey(it->entity, it->id));
            it = m_rows.erase(it);
        }
    };
    QSet<QString> goneShows;
    for (const QString &entity : kEntities)
        for (const qint64 id : m_tombstones.value(entity))
            if (const Row *gone = rowById(entity, id)) {
                if (entity == kManga) goneShows.insert(gone->show);
                m_dropped.append({entity, id});
                m_byId.remove(idKey(entity, id));
                m_rows.remove(mapKey(entity, gone->key));
            }
    dropShows(goneShows);

    for (const QString &entity : kEntities) {
        for (const QJsonValue &value : std::as_const(m_pulled[entity])) {
            const QJsonObject wire = value.toObject();
            const qint64 id = wire.value(QLatin1String("clientId")).toInteger();
            QString show, key;
            if (entity == kCategories) {
                key = wire.value(QLatin1String("name")).toString();
                if (wire.value(QLatin1String("forItemType")).toString() != kAnime || !kLists.contains(key)) continue;
                // of two lists with one name, the one known first; one made here and not sent yet gives way
                if (const Row *same = row(entity, key); same && same->id != id && !same->json.isEmpty()) continue;
            } else if (entity == kManga) {
                show = key = wire.value(QLatin1String("link")).toString();
                const Extension *site = siteOf(wire);
                if (key.isEmpty() || wire.value(QLatin1String("itemType")).toString() != kAnime || !site) {
                    // moved to a site AoWave lacks; resending the old row would write its link back, so drop it
                    if (const Row *moved = rowById(entity, id)) dropShows({moved->show});
                    continue;
                }
                // the same link on another site is another show, but AoWave keys shows and rows by link
                QSqlQuery owned = prepared(db, QStringLiteral("SELECT 1 FROM shows WHERE link = ? AND provider <> ? UNION ALL "
                                                              "SELECT 1 FROM history WHERE link = ? AND provider <> ?"),
                                           {key, site->provider, key, site->provider});
                if (!exec(owned)) continue;
                const Row *other = row(entity, key);
                if (owned.next() || (other && other->id != id && !other->json.isEmpty() && siteOf(other->json) != site)) continue;
            } else {
                const Row *manga = rowById(kManga, wire.value(QLatin1String("mangaClientId")).toInteger());
                if (!manga) continue;
                show = manga->show;
                key = entity == kChapters ? chapterKey(show, wire.value(QLatin1String("url")).toString()) : show;
                if (entity == kChapters && wire.value(QLatin1String("url")).toString().isEmpty()) continue;
            }
            Row *target = rowById(entity, id);
            if (target && target->key != key) {
                // an id the hub reused starts over under its new key; the show's marks here go out again
                if (entity == kManga) {
                    dropShows({target->show});
                } else {
                    m_byId.remove(idKey(entity, id));
                    m_rows.remove(mapKey(entity, target->key));
                    m_dropped.append({entity, id});
                }
                target = nullptr;
            }
            if (!target) target = row(entity, key);
            // our own send whose answer never came is not a change there over a later one here
            if (const auto sent = m_unanswered.constFind(mapKey(entity, key)); sent != m_unanswered.cend()
                && sent->second.value(QLatin1String("updatedAt")) == wire.value(QLatin1String("updatedAt"))) {
                if (!target) target = &add(entity, show, key, id);
                setId(*target, id);
                agree(*target, sent->first, wire);
                continue;
            }
            const bool known = target && !target->json.isEmpty();
            if (known && wire.value(QLatin1String("updatedAt")).toInteger() <= target->updatedAt) continue;
            const auto local = mine.constFind(mapKey(entity, key));
            const bool here = local != mine.cend();
            const QJsonValue agreedAdded = known && target->json.contains(QLatin1String("dateAdded"))
                                               ? target->json.value(QLatin1String("dateAdded")) : QJsonValue();
            const QJsonValue changeHere = known ? target->json.value(kChangedHere) : QJsonValue();
            // any save there restamps a row, so its older state can win on the hub; it is sent back
            bool stale = false, older = false;
            if (known && here && entity == kManga) {
                const int list = listOf(wire);
                const bool favorite = local->fields.value(QLatin1String("favorite")).toBool();
                if (list != (favorite ? int(kLists.indexOf(local->fields.value(QLatin1String("list")).toString())) : -1)) {
                    // dateAdded is kept by a move or Remove, 0 after the heart, absent if only opened, else new
                    const QJsonValue added = wire.value(QLatin1String("dateAdded"));
                    const bool same = added.isDouble() && agreedAdded.isDouble()
                                      && added.toInteger() == agreedAdded.toInteger();
                    const bool newer = added.isDouble() && added.toInteger() > target->updatedAt;
                    const bool heart = list < 0 && added.isDouble() && added.toInteger() == 0;
                    // a removal or a move made by a copy of an older entry
                    older = favorite && agreedAdded.toInteger() > 0 && !same && !newer && !heart;
                    // a copy with the day added here has pulled it, so its list is its own, not a restored one
                    const QJsonObject change = changeHere.toObject();
                    const int was = change.value(QLatin1String("was")).toInt();
                    const bool resaved = !change.isEmpty() && list == was && !(was < 0 && same)
                                         && wire.value(QLatin1String("updatedAt")).toInteger()
                                                - change.value(QLatin1String("at")).toInteger() < kResavedMs
                                         && !newer && !onlyLibraryChanged(wire, target->json);
                    stale = older || resaved;
                }
            } else if (known && here && entity == kChapters) {
                // a list refresh there saves untouched episodes, which must not clear a mark here
                const EpisodeState state = stateOf(wire);
                stale = !state.read && state.fraction < 0
                        && (staleShows.contains(show)
                            || (!state.touched && local->fields.value(QLatin1String("read")).toBool()));
            } else if (known && here && entity == kHistories) {
                stale = wire.value(QLatin1String("date")).toInteger()
                        < local->fields.value(QLatin1String("date")).toInteger();
            }
            if (older) staleShows.insert(show);
            // unsent changes here win; a row new here yields to local state, after the first sync to any
            bool keep = false;
            if (known) keep = here && changedHere(entity, local->fields, target->base);
            else if (here && entity == kManga) keep = local->fields.value(QLatin1String("favorite")).toBool();
            else if (here && entity == kChapters) keep = local->fields.value(QLatin1String("read")).toBool() || !m_first;
            else if (here && entity == kHistories)
                keep = local->fields.value(QLatin1String("date")).toInteger()
                       >= wire.value(QLatin1String("date")).toInteger();
            if (!target) target = &add(entity, show, key, id);
            setId(*target, id);
            target->json = wire;
            // keep the agreed day, or that device's older entry passes for the agreed one next time
            if (stale && entity == kManga) {
                target->json.insert(QStringLiteral("dateAdded"), agreedAdded);
                if (changeHere.isObject()) target->json.insert(kChangedHere, changeHere);
            }
            target->updatedAt = wire.value(QLatin1String("updatedAt")).toInteger();
            touch(*target);
            if (keep || stale) {
                // goes back as it is here
                if (!known || stale) target->base = {};
                continue;
            }
            if (entity == kManga) reset = applyManga(*target) || reset;
            else if (entity == kChapters) applyChapter(*target, reset, played);
            else if (entity == kHistories) played = applyHistory(*target) || played;
            applied.insert(mapKey(entity, key));
            if (!show.isEmpty()) shows.insert(show);
        }
    }
    rebase(applied);
    if (syncedAt > 0) m_since = syncedAt;
    saveRows();
    if (m_failed || (atomic && !db.commit())) {
        logError() << "Sync" << "Could not apply what the hub sent:" << db.lastError().text();
        if (atomic) db.rollback();
        // the next run asks again from the last saved point
        reload();
        m_added.clear();
        m_told.clear();
        m_library.reloadFromStore();
        return false;
    }
    m_dirty.clear();
    m_dropped.clear();
    m_pulled.clear();
    m_tombstones.clear();
    if (reset) m_library.reloadFromStore();
    else if (played) m_library.reloadHistory();
    for (const auto &[link, provider, type] : std::exchange(m_added, {})) m_library.fetchEpisodeCount(link, provider, type);
    if (const QStringList told = std::exchange(m_told, {}); !told.isEmpty()) {
        QString message = told.mid(0, 3).join(QLatin1Char(' '));
        if (told.size() > 3) message += QLatin1Char(' ') + tr("And %1 more.").arg(told.size() - 3);
        m_library.addMessage(tr("Mangayomi sync"), message);
    }
    for (const QString &show : std::as_const(shows))
        if (const auto list = m_library.openList(show)) {
            m_library.restoreEpisodeProgress(list);
            emit listUpdated(show);
        }
    return true;
}

// the list a title is in, by the first of the five it names, else Watching; -1 when in none
int MangayomiSync::listOf(const QJsonObject &manga) {
    if (!manga.value(QLatin1String("favorite")).toBool()) return -1;
    for (const QJsonValue &id : manga.value(QLatin1String("categoryClientIds")).toArray())
        if (const Row *category = rowById(kCategories, id.toInteger())) return int(kLists.indexOf(category->key));
    return Library::Watching;
}

bool MangayomiSync::applyManga(const Row &manga) {
    const Extension *source = siteOf(manga.json);
    if (!source) return false;
    QSqlDatabase db = m_library.database();
    const int type = listOf(manga.json);
    QSqlQuery current = prepared(db, QStringLiteral("SELECT library_type FROM shows WHERE link = ?"), {manga.key});
    const int was = exec(current) && current.next() ? current.value(0).toInt() : -1;
    const QString title = manga.json.value(QLatin1String("name")).toString(manga.key);
    if (type < 0) {
        if (was < 0) return false;
        QSqlQuery remove = prepared(db, QStringLiteral("DELETE FROM shows WHERE link = ?"), {manga.key});
        if (!exec(remove)) return false;
        m_told << tr("Removed “%1” from the library.").arg(title);
        return true;
    }
    if (was == type) return false;
    const QString list = tr(qUtf8Printable(kLists.at(type)));
    if (was >= 0) {
        QSqlQuery move = prepared(db, QStringLiteral("UPDATE shows SET library_type = ?, sort_order = "
                                                     "(SELECT IFNULL(MAX(sort_order), -1) + 1 FROM shows WHERE library_type = ?) "
                                                     "WHERE link = ?"), {type, type, manga.key});
        if (!exec(move)) return false;
        m_told << tr("Moved “%1” to %2.").arg(title, list);
        return true;
    }
    // a show added elsewhere starts at History's place but not its total, as Library::add does
    QSqlQuery insert = prepared(db, QStringLiteral(
        "INSERT INTO shows (link, title, cover, provider, library_type, last_watched_index, progress, total_episodes, "
        "show_type, place_count, sort_order) "
        "SELECT ?, ?, ?, ?, ?, IFNULL(h.last_watched_index, -1), IFNULL(h.progress, 0), 0, "
        "IFNULL(h.show_type, 0), IFNULL(h.place_count, -1), "
        "(SELECT IFNULL(MAX(sort_order), -1) + 1 FROM shows WHERE library_type = ?) "
        "FROM (SELECT 1) LEFT JOIN history h ON h.link = ?"),
        {manga.key, title, manga.json.value(QLatin1String("imageUrl")).toString(), source->provider, type, type,
         manga.key});
    if (!exec(insert)) return false;
    m_told << tr("Added “%1” to %2.").arg(title, list);
    m_added.append({manga.key, source->provider, type});
    repend(manga.key);
    return true;
}

bool MangayomiSync::applyChapter(Row &chapter, bool &reset, bool &played) {
    const Row *manga = row(kManga, chapter.show);
    const Extension *source = manga ? siteOf(manga->json) : nullptr;
    if (!source) return false;
    const QString url = chapter.key.mid(chapter.show.size() + 1);
    const EpisodeState state = stateOf(chapter.json);
    const double watched = Settings::instance().watchedPercent();
    QSqlDatabase db = m_library.database();
    // a list row sorts before a mark parked below the list for the same episode
    QSqlQuery marks = prepared(db, QStringLiteral("SELECT episode_index, episode_link, progress FROM episode_progress "
                                                  "WHERE show_link = ? ORDER BY episode_index < 0, episode_index"),
                               {chapter.show});
    if (!exec(marks)) return false;
    while (marks.next()) {
        if (wireUrl(source->provider, marks.value(1).toString()) != url) continue;
        chapter.pending = false;
        const double stored = marks.value(2).toDouble();
        double progress = stored;
        if (state.read) progress = stored >= watched ? stored : 100;
        else if (state.fraction >= 0) progress = state.fraction * 100;
        // unmarks only a touched one; a part watched here stays, since a refresh there sends neither
        else if (stored >= watched && state.touched) progress = 0;
        if (progress == stored) return false;
        const int index = marks.value(0).toInt();
        // before the place it would still count as watched (PlaylistItem::unmarked)
        if ((progress == 0 || (stored < 0 && progress < watched)) && index < placeOf(chapter.show)) progress = -1;
        if (progress == stored) return false;
        QSqlQuery update = prepared(db, QStringLiteral("UPDATE episode_progress SET progress = ? "
                                                       "WHERE show_link = ? AND episode_index = ?"),
                                    {progress, chapter.show, index});
        if (!exec(update)) return false;
        if (stored < watched && progress >= watched) m_crossed.insert(mapKey(kChapters, chapter.key));
        for (const QString &table : {QStringLiteral("shows"), QStringLiteral("history")}) {
            QSqlQuery copy = prepared(db, QStringLiteral("UPDATE %1 SET progress = ? WHERE link = ? AND last_watched_index = ?")
                                              .arg(table), {progress, chapter.show, index});
            if (!exec(copy)) return false;
            if (copy.numRowsAffected() > 0) (table == QLatin1String("shows") ? reset : played) = true;
        }
        return true;
    }
    // not in a list seen here yet, so placed once it opens
    chapter.pending = state.read || state.fraction > 0;
    if (chapter.pending) m_pendingShows.insert(chapter.show);
    return false;
}

bool MangayomiSync::applyHistory(Row &history) {
    const Row *manga = row(kManga, history.show);
    const Extension *source = manga ? siteOf(manga->json) : nullptr;
    if (!source) return false;
    QSqlDatabase db = m_library.database();
    const qint64 date = history.json.value(QLatin1String("date")).toInteger() / 1000;
    QSqlQuery own = prepared(db, QStringLiteral("SELECT last_played_at FROM history WHERE link = ?"), {history.show});
    if (!exec(own)) return false;
    const qint64 here = own.next() ? own.value(0).toLongLong() : -1;
    history.pending = false;
    if (date <= 0 || here > date) return false;
    QSqlQuery played = prepared(db, QStringLiteral(
        "INSERT INTO history (link, title, cover, provider, last_watched_index, total_episodes, last_played_at, progress) "
        "VALUES (?, ?, ?, ?, -1, 0, ?, 0) ON CONFLICT(link) DO UPDATE SET last_played_at = excluded.last_played_at, "
        "hidden = 0"),
        {history.show, manga->json.value(QLatin1String("name")).toString(),
         manga->json.value(QLatin1String("imageUrl")).toString(), source->provider, date});
    const bool keeps = Settings::instance().keepHistory();
    if (keeps && here != date && !exec(played)) return false;
    // with History off only a library show has a place to move
    history.pending = (keeps || m_library.linkExists(history.show)) && !placeHistory(history);
    if (history.pending) m_pendingShows.insert(history.show);
    return keeps && here != date;
}

bool MangayomiSync::placeHistory(const Row &history) {
    const Row *chapter = rowById(kChapters, history.json.value(QLatin1String("chapterClientId")).toInteger());
    const Row *manga = row(kManga, history.show);
    const Extension *source = manga ? siteOf(manga->json) : nullptr;
    if (!chapter || !source || chapter->show != history.show) return false;
    const QString url = chapter->key.mid(history.show.size() + 1);
    QSqlQuery marks = prepared(m_library.database(), QStringLiteral(
        "SELECT episode_index, episode_link, episode_number FROM episode_progress "
        "WHERE show_link = ? AND episode_index >= 0"),
        {history.show});
    if (!exec(marks)) return false;
    while (marks.next())
        if (wireUrl(source->provider, marks.value(1).toString()) == url) {
            // extras and trailers never move the place; unnumbered ones wait for the list to say which
            const auto list = m_library.openList(history.show);
            const auto item = list ? list->at(marks.value(0).toInt()) : nullptr;
            if (!item && marks.value(2).toString().isEmpty()) return false;
            if (!item || (!item->extra && !item->preview))
                movePlace(history.show, marks.value(0).toInt(), *chapter, m_crossed.contains(mapKey(kChapters, chapter->key)));
            return true;
        }
    return false;
}

int MangayomiSync::placeOf(const QString &show) {
    QSqlQuery place = prepared(m_library.database(), QStringLiteral("SELECT last_watched_index FROM shows WHERE link = ? UNION ALL "
                                                                    "SELECT last_watched_index FROM history WHERE link = ? LIMIT 1"),
                               {show, show});
    return exec(place) && place.next() ? place.value(0).toInt() : -1;
}

// moves as a play here would, back only to an episode just watched past the mark
void MangayomiSync::movePlace(const QString &show, int row, const Row &chapter, bool crossed) {
    const QSqlDatabase db = m_library.database();
    if (row < placeOf(show) && !crossed) return;
    QSqlQuery stored = prepared(db, QStringLiteral("SELECT progress FROM episode_progress "
                                                   "WHERE show_link = ? AND episode_index = ?"), {show, row});
    const double progress = exec(stored) && stored.next() ? stored.value(0).toDouble() / 100.0 : 0.0;
    m_library.updateProgress(show, row, progress, stateOf(chapter.json).seconds);
    emit placeMoved(show, row);
}

// a show re-added after the prune dropped its marks takes the hub's once its list opens
void MangayomiSync::repend(const QString &show) {
    QSqlQuery marks = prepared(m_library.database(), QStringLiteral("SELECT 1 FROM episode_progress "
                                                                    "WHERE show_link = ? LIMIT 1"), {show});
    if (!exec(marks) || marks.next()) return;
    for (Row &waiting : m_rows) {
        if (waiting.show != show || waiting.pending || waiting.json.isEmpty()) continue;
        const EpisodeState state = stateOf(waiting.json);
        if (waiting.entity != kHistories && !(waiting.entity == kChapters && (state.read || state.fraction > 0))) continue;
        waiting.pending = true;
        touch(waiting);
        m_pendingShows.insert(show);
    }
}

void MangayomiSync::onRestoring(const QSharedPointer<PlaylistItem> &list) {
    if (m_holds > 0 || !paired() || !list || !loadRows()) return;
    const QString show = list->link;
    if (!m_pendingShows.contains(show)) return;
    const Row *manga = row(kManga, show);
    const Extension *source = manga ? siteOf(manga->json) : nullptr;
    if (!source) return;
    QHash<QString, int> rowOf;
    for (int i = 0; i < list->count(); ++i)
        if (const auto item = list->at(i); !item->link.isEmpty()) rowOf.insert(wireUrl(source->provider, item->link), i);
    const auto rowFor = [&](const Row &chapter) { return rowOf.value(chapter.key.mid(show.size() + 1), -1); };

    QSqlDatabase db = m_library.database();
    // a row holding another episode's mark gets this one parked below, for the restore to move
    QHash<int, QString> taken;
    QHash<int, double> before;
    int park = -2;
    QSqlQuery marks = prepared(db, QStringLiteral("SELECT episode_index, episode_link, progress FROM episode_progress "
                                                  "WHERE show_link = ?"), {show});
    if (exec(marks))
        while (marks.next()) {
            taken.insert(marks.value(0).toInt(), marks.value(1).toString());
            before.insert(marks.value(0).toInt(), marks.value(2).toDouble());
            park = std::min(park, marks.value(0).toInt() - 1);
        }
    // a mark without a link belongs to its row's own episode
    const auto ownRow = [&](int at) {
        return !taken.contains(at) || taken.value(at).isEmpty() || taken.value(at) == list->at(at)->link;
    };
    const double watched = Settings::instance().watchedPercent();
    QSet<QString> placed, crossed;
    Row *history = nullptr;
    bool left = false;
    QScopedValueRollback applying(m_applying, true);
    QSqlQuery insert = prepared(db, QStringLiteral(
        "INSERT INTO episode_progress (show_link, episode_index, progress, episode_link, episode_number) "
        "VALUES (?, ?, ?, ?, IFNULL(?, '')) ON CONFLICT(show_link, episode_index) DO UPDATE SET progress = excluded.progress, "
        "episode_link = excluded.episode_link, episode_number = excluded.episode_number"));
    for (Row &waiting : m_rows) {
        if (!waiting.pending || waiting.show != show) continue;
        if (waiting.entity == kHistories) {
            history = &waiting;
            continue;
        }
        const int at = rowFor(waiting);
        if (at < 0) {
            left = true;
            continue;
        }
        const auto item = list->at(at);
        const EpisodeState state = stateOf(waiting.json);
        const bool own = ownRow(at);
        const int index = own ? at : park--;
        const double was = own ? before.value(at, 0.0) : 0.0;
        const double there = state.read ? 100.0 : state.fraction * 100.0;
        // the higher of the two, as both are marks or plays of this episode, but one unmarked stays so
        const double mark = was < 0 && there < watched && index < placeOf(show) ? -1 : std::max(was, there);
        for (const QVariant &bind : QVariantList{show, index, mark, item->link, item->seasonNumber()})
            insert.addBindValue(bind);
        if (!exec(insert)) {
            left = true;
            continue;
        }
        if (own && state.read && was < watched) crossed.insert(mapKey(waiting.entity, waiting.key));
        taken.insert(index, item->link);
        waiting.pending = false;
        touch(waiting);
        placed.insert(mapKey(waiting.entity, waiting.key));
    }
    if (history) {
        const Row *chapter = rowById(kChapters, history->json.value(QLatin1String("chapterClientId")).toInteger());
        // the place waits for its episode's mark, or it would move to an episode left unwatched
        const int at = chapter && chapter->show == show && !chapter->pending ? rowFor(*chapter) : -1;
        QSqlQuery own = prepared(db, QStringLiteral("SELECT last_played_at FROM history WHERE link = ?"), {show});
        if (exec(own) && own.next()
            && own.value(0).toLongLong() > history->json.value(QLatin1String("date")).toInteger() / 1000) {
            // played here since, so History's place stays and is sent back
            history->pending = false;
            history->base = {};
            touch(*history);
        } else if (at >= 0 && ownRow(at)) {
            if (!list->at(at)->extra && !list->at(at)->preview)
                movePlace(show, at, *chapter, crossed.contains(mapKey(kChapters, chapter->key)));
            history->pending = false;
            touch(*history);
            placed.insert(mapKey(kHistories, show));
        } else {
            left = true;
        }
    }
    if (!left) m_pendingShows.remove(show);
    rebase(placed, show);
    persist();
}
