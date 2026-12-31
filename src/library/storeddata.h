#pragma once
#include "app/async.h"
#include <QFuture>
#include <QHash>
#include <QObject>
#include <QStringList>
#include <QUrl>
#include <QVariantList>
#include <QVariantMap>
#include <qqmlintegration.h>

class Library;

// Settings > Files and data; what comes back by itself (sites, pictures, made, logs) has no Undo
class StoredData : public QObject {
    Q_OBJECT
    QML_ANONYMOUS
    // keys sites, pictures, shaders, danmaku, names, library, logs, other, all; empty until measured
    Q_PROPERTY(QVariantMap bytes READ bytes NOTIFY bytesChanged)
    Q_PROPERTY(bool busy READ busy NOTIFY busyChanged)
    // how many shows, files, days, searches and choices are kept
    Q_PROPERTY(QVariantMap counts READ counts NOTIFY countsChanged)
public:
    explicit StoredData(Library &library, QObject *parent = nullptr);
    ~StoredData();

    QVariantMap bytes() const { return m_bytes; }
    bool busy() const { return m_busy; }
    QVariantMap counts() const;

    // what was asked to go has gone when it returns
    void finish();

    Q_INVOKABLE void measure();
    // rows of one kind, newest first, with id, title and their line's text
    Q_INVOKABLE QVariantList list(const QString &kind) const;
    // drops all, older than months, or only ids; returns an undo/settle number, 0 if nothing went
    Q_INVOKABLE int drop(const QString &kind, int months = 0, const QStringList &ids = {});
    // everything known of one show but its list and its tracker links
    Q_INVOKABLE int dropShow(const QString &link);
    Q_INVOKABLE void undo(int dropped);
    Q_INVOKABLE void settle(int dropped);
    // sites, pictures, made or logs; site is one of list("sites")
    Q_INVOKABLE void empty(const QString &part, const QString &site = {});

    // one file of library, History, marks, statistics and settings, without anything that signs in
    Q_INVOKABLE void saveCopy(const QUrl &file);
    // takes the place of what is there; a number for undo and settle, 0 when it could not be read
    Q_INVOKABLE int readCopy(const QUrl &file);
    // Mangayomi's file; reading adds to what is here and gives the message and its undo number, dropped
    Q_INVOKABLE void saveBackup(const QUrl &file);
    Q_INVOKABLE QVariantMap readBackup(const QUrl &file);

    // bytes under a data folder by part, without skipped; what emptied names is deleted on the way
    static QVariantMap sweep(const QString &dataDir, const QString &skipped, const QStringList &emptied = {}, const QString &site = {},
                             const CancelToken &cancel = {});

signals:
    void bytesChanged();
    void busyChanged();
    void countsChanged();
    // the servers picked were deleted or brought back
    void serversChanged();
    // signals round a copy read back; stays says it is still in place once its Undo is over
    void copying();
    void taken();
    void copied(bool stays);

private:
    void work(const QStringList &emptied, const QString &site);
    int keep(const QVariantMap &dropped);
    QString writeCopy(const QString &path) const;
    QString takeCopy(const QString &path);
    // a change that a copy made before it takes back; failed says why it did not come about
    int undoable(const QString &failed, const std::function<QString()> &change);

    Library &m_library;
    QVariantMap m_bytes;
    QHash<int, QVariantMap> m_dropped;
    int m_last = 0;
    CancelToken m_cancel;
    QFuture<void> m_work;
    bool m_busy = false;
};
