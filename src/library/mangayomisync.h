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

class MangayomiSync : public QObject {
    Q_OBJECT
    QML_ANONYMOUS
    Q_PROPERTY(bool paired READ paired NOTIFY changed)
    Q_PROPERTY(bool syncing READ syncing NOTIFY changed)
    Q_PROPERTY(QString hub READ hub NOTIFY changed)
    Q_PROPERTY(qint64 lastSync READ lastSync NOTIFY changed)
    Q_PROPERTY(QString lastError READ lastError NOTIFY changed)
    Q_PROPERTY(bool mustPair READ mustPair NOTIFY changed)
    Q_PROPERTY(int shows READ shows NOTIFY changed)
public:
    explicit MangayomiSync(Library &library, QObject *parent = nullptr);

    bool paired() const { return !m_hub.isEmpty(); }
    bool syncing() const { return m_running; }
    QString hub() const { return m_hub; }
    qint64 lastSync() const { return m_lastSync; }
    QString lastError() const { return m_error; }
    // no sync goes through until it is paired anew
    bool mustPair() const { return m_mustPair; }
    int shows() const { return m_shows; }

    Q_INVOKABLE void pair(const QString &invite);
    // the hub may take minutes to answer; after a cancel pairFinished never comes
    Q_INVOKABLE void cancelPairing();
    Q_INVOKABLE void unpair();
    // while an Undo waits; what replaced everything is then merged, or old marks would go out as new
    void hold(bool replaces);
    void release(bool replaced);
    Q_INVOKABLE void syncNow() { requestSync(0); }
    void requestSync(int delayMs = 5000);
    void syncIfStale();
    static inline qint64 staleMs = 60'000;
    void flush();

    using Reply = std::function<void(int status, const QByteArray &body)>;
    using Transport = std::function<void(const QString &path, const QByteArray &body, const QByteArray &code,
                                         const Reply &reply)>;
    void setTransport(Transport transport) { m_transport = std::move(transport); }

signals:
    void changed();
    void pairFinished(bool ok, const QString &message);
    void listUpdated(const QString &show);
    void placeMoved(const QString &show, int row);
    void finished(bool ok);

private:
    struct Row {
        QString entity, show, key;
        qint64 id = 0;
        QJsonObject json, base;
        qint64 updatedAt = 0;
        bool pending = false;
    };
    struct Local {
        QString entity, show, key;
        QJsonObject fields, create;
        qint64 changedAt = 0;   // ms, 0 where nothing says when
    };
    enum class Phase { Pull, Push };

    void post(const QString &base, const QByteArray &pin, const QString &path, const QByteArray &body,
              const QByteArray &code, const Reply &reply);
    void tryPair(const QStringList &hubs, int at, const QByteArray &pin, const QByteArray &code, quint64 pairing);
    bool loadIdentity();
    void forget();
    void run();
    void send(const QJsonObject &rows);
    void onAnswer(int status, const QByteArray &body);
    void startPush();
    void sendChunk();
    // the rows on their way, whose answer is not waited for
    void setAside();
    void finish(const QString &error = {}, bool mustPair = false);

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
    int placeOf(const QString &show);
    void movePlace(const QString &show, int row, const Row &chapter, bool crossed);
    void repend(const QString &show);
    void onRestoring(const QSharedPointer<PlaylistItem> &list);

    Library &m_library;
    QNetworkAccessManager *m_nam = nullptr;
    QNetworkAccessManager *m_pairNam = nullptr;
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
    int m_holds = 0;
    bool m_mergeLater = false;
    quint64 m_pairing = 0;
    bool m_applying = false;
    bool m_failed = false;
    // one more for each pairing and unpairing, so answers to an earlier one are dropped
    quint64 m_generation = 0;
    qint64 m_lastSync = 0;
    QString m_error;
    bool m_mustPair = false;
    int m_failures = 0;
    int m_shows = 0;

    Phase m_phase = Phase::Pull;
    bool m_first = false;
    qint64 m_since = 0;
    QJsonObject m_cursors;
    QHash<QString, QJsonArray> m_pulled;
    QHash<QString, QList<qint64>> m_tombstones;
    QHash<QString, QList<QPair<Local, QJsonObject>>> m_queue;
    QList<QPair<Local, QJsonObject>> m_inFlight;
    // sent rows never answered, which the hub may have taken, by entity "\n" key
    QHash<QString, QPair<Local, QJsonObject>> m_unanswered;
    QSet<QString> m_crossed;

    bool m_loaded = false;
    // a map, whose rows stay put as others are added
    QMap<QString, Row> m_rows;           // entity "\n" key
    QHash<QString, QString> m_byId;      // entity "\n" id, to the key
    QSet<QString> m_dirty;
    QList<QPair<QString, qint64>> m_dropped;
    // {link, provider, list} of shows a pull added
    QList<std::tuple<QString, QString, int>> m_added;
    QStringList m_told;
    QSet<QString> m_pendingShows;
};
