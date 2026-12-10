#pragma once
#include <QHash>
#include <QJsonArray>
#include <QJsonObject>
#include <QMap>
#include <QObject>
#include <QSet>
#include <QSharedPointer>
#include <QSslCertificate>
#include <QSslKey>
#include <QTimer>
#include <functional>
#include <tuple>
#include <qqmlintegration.h>

class Library;
class PlaylistItem;
class QNetworkAccessManager;
class QSqlQuery;

// AoWave as one more device of the Mangayomi fork's sync hub: lists, watched marks, positions and
// History both ways, the newest change winning; dev/sync.md has the mapping
class MangayomiSync : public QObject {
    Q_OBJECT
    QML_ANONYMOUS
    Q_PROPERTY(bool paired READ paired NOTIFY changed)
    Q_PROPERTY(bool syncing READ syncing NOTIFY changed)
    Q_PROPERTY(QString hub READ hub NOTIFY changed)
    Q_PROPERTY(qint64 lastSync READ lastSync NOTIFY changed)
    Q_PROPERTY(QString lastError READ lastError NOTIFY changed)
    Q_PROPERTY(int shows READ shows NOTIFY changed)
public:
    explicit MangayomiSync(Library &library, QObject *parent = nullptr);

    bool paired() const { return !m_hub.isEmpty(); }
    bool syncing() const { return m_running; }
    QString hub() const { return m_hub; }
    qint64 lastSync() const { return m_lastSync; }
    QString lastError() const { return m_error; }
    int shows() const { return m_shows; }

    // a mangayomi-sync://pair link from the hub's pair command or admin page; pairFinished answers
    Q_INVOKABLE void pair(const QString &invite);
    Q_INVOKABLE void unpair();
    Q_INVOKABLE void syncNow() { requestSync(0); }
    // the earliest time asked for wins
    void requestSync(int delayMs = 5000);
    // back at the window, so what another device sent is in before a pick
    void syncIfStale();
    static inline qint64 staleMs = 60'000;
    // at quit, a sync a change asked for gets a few seconds
    void flush();

    using Reply = std::function<void(int status, const QByteArray &body)>;
    // tests answer requests themselves: the path ("/pair", "/api/sync/v1"), the body and a pairing code
    using Transport = std::function<void(const QString &path, const QByteArray &body, const QByteArray &code,
                                         const Reply &reply)>;
    void setTransport(Transport transport) { m_transport = std::move(transport); }

signals:
    void changed();
    void pairFinished(bool ok, const QString &message);
    // a pull changed the marks of a show whose list is open
    void listUpdated(const QString &show);
    // a pull moved a show's place to this row
    void placeMoved(const QString &show, int row);
    void finished(bool ok);

private:
    // a hub row as last agreed: its JSON, and AoWave's own fields then (base)
    struct Row {
        QString entity, show, key;
        qint64 id = 0;
        QJsonObject json, base;
        qint64 updatedAt = 0;
        bool pending = false;
    };
    // AoWave's side of a row: its fields in AoWave's terms, and what a row the hub lacks needs besides
    struct Local {
        QString entity, show, key;
        QJsonObject fields, create;
    };
    enum class Phase { Pull, Push };

    void post(const QString &base, const QByteArray &pin, const QString &path, const QByteArray &body,
              const QByteArray &code, const Reply &reply);
    void tryPair(const QStringList &hubs, int at, const QByteArray &pin, const QByteArray &code);
    bool loadIdentity();
    void forget();
    void run();
    void send(const QJsonObject &rows);
    void onAnswer(int status, const QByteArray &body);
    void startPush();
    void sendChunk();
    void finish(const QString &error = {});

    bool loadRows();
    bool persist();
    void saveRows();
    void reload();
    bool exec(QSqlQuery &query);
    Row *row(const QString &entity, const QString &key);
    Row *rowById(const QString &entity, qint64 id);
    Row &add(const QString &entity, const QString &show, const QString &key, qint64 id);
    void setId(Row &row, qint64 id);
    void touch(const Row &row) { m_dirty.insert(row.entity + QLatin1Char('\n') + row.key); }
    void agree(Row &sent, const Local &local, QJsonObject wire);

    // ok is false when a read failed, which must not pass for an empty library
    QList<Local> locals(const QString &onlyShow = {}, bool *ok = nullptr) const;
    void rebase(const QSet<QString> &keys, const QString &onlyShow = {});
    bool applyPulled(qint64 syncedAt);
    int listOf(const QJsonObject &manga);
    bool applyManga(const Row &row);
    bool applyChapter(Row &row, bool &reset, bool &played);
    bool applyHistory(Row &row);
    bool placeHistory(const Row &history);
    void movePlace(const QString &show, int row, const Row &chapter, bool crossed);
    void repend(const QString &show);
    void onRestoring(const QSharedPointer<PlaylistItem> &list);

    Library &m_library;
    QNetworkAccessManager *m_nam = nullptr;
    Transport m_transport;
    QString m_hub;
    QByteArray m_pin;
    QSslCertificate m_certificate;
    QSslKey m_key;

    QTimer m_timer;
    qint64 m_due = 0;
    bool m_soon = false;
    bool m_running = false;
    bool m_again = false;
    bool m_applying = false;
    // a statement failed since this was last cleared
    bool m_failed = false;
    // one more for each pairing and unpairing, so answers to an earlier one are dropped
    quint64 m_generation = 0;
    qint64 m_lastSync = 0;
    QString m_error;
    int m_failures = 0;
    int m_shows = 0;

    // one run: the pages pulled so far, and the rows still to send
    Phase m_phase = Phase::Pull;
    bool m_first = false;
    qint64 m_since = 0;
    QJsonObject m_cursors;
    QHash<QString, QJsonArray> m_pulled;
    QHash<QString, QList<qint64>> m_tombstones;
    QHash<QString, QList<QPair<Local, QJsonObject>>> m_queue;
    QList<QPair<Local, QJsonObject>> m_inFlight;
    // sent rows whose answer never came, by entity "\n" key: the hub may have taken them
    QHash<QString, QPair<Local, QJsonObject>> m_unanswered;
    // episodes this pull took past the watched mark here, by entity "\n" key
    QSet<QString> m_crossed;

    bool m_loaded = false;
    // a map, whose rows stay put as others are added
    QMap<QString, Row> m_rows;           // entity "\n" key
    QHash<QString, QString> m_byId;      // entity "\n" id, to the key
    QSet<QString> m_dirty;
    QList<QPair<QString, qint64>> m_dropped;
    // shows a pull added, whose episode counts are fetched once it is saved: link, provider and list
    QList<std::tuple<QString, QString, int>> m_added;
    QSet<QString> m_pendingShows;
};
