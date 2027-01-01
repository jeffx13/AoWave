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

class StoredData : public QObject {
    Q_OBJECT
    QML_ANONYMOUS
    // keys sites, pictures, shaders, danmaku, names, library, logs, other, all; empty until measured
    Q_PROPERTY(QVariantMap bytes READ bytes NOTIFY bytesChanged)
    Q_PROPERTY(bool busy READ busy NOTIFY busyChanged)
    Q_PROPERTY(QVariantMap counts READ counts NOTIFY countsChanged)
public:
    explicit StoredData(Library &library, QObject *parent = nullptr);
    ~StoredData();

    QVariantMap bytes() const { return m_bytes; }
    bool busy() const { return m_busy; }
    QVariantMap counts() const;

    void finish();

    Q_INVOKABLE void measure();
    Q_INVOKABLE QVariantList list(const QString &kind) const;
    // returns an undo number, 0 if nothing went
    Q_INVOKABLE int drop(const QString &kind, int months = 0, const QStringList &ids = {});
    Q_INVOKABLE int dropShow(const QString &link);
    Q_INVOKABLE void undo(int dropped);
    Q_INVOKABLE void settle(int dropped);
    // sites, pictures, made or logs; site is one of list("sites")
    Q_INVOKABLE void empty(const QString &part, const QString &site = {});

    // leaves out anything that signs in
    Q_INVOKABLE void saveCopy(const QUrl &file);
    // 0 when it could not be read
    Q_INVOKABLE int readCopy(const QUrl &file);
    Q_INVOKABLE void saveBackup(const QUrl &file);
    Q_INVOKABLE QVariantMap readBackup(const QUrl &file);

    // bytes under a data folder by part, without skipped; what emptied names is deleted on the way
    static QVariantMap sweep(const QString &dataDir, const QString &skipped, const QStringList &emptied = {}, const QString &site = {},
                             const CancelToken &cancel = {});

signals:
    void bytesChanged();
    void busyChanged();
    void countsChanged();
    void serversChanged();
    // replaces is false for a backup, which only adds
    void copying(bool replaces);
    void taken();
    void copied(bool replaced);

private:
    void work(const QStringList &emptied, const QString &site);
    int keep(const QVariantMap &dropped);
    QString writeCopy(const QString &path) const;
    QString takeCopy(const QString &path);
    int undoable(bool replaces, const QString &failed, const std::function<QString()> &change);

    Library &m_library;
    QVariantMap m_bytes;
    QHash<int, QVariantMap> m_dropped;
    int m_last = 0;
    CancelToken m_cancel;
    QFuture<void> m_work;
    bool m_busy = false;
};
