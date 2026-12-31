#pragma once
#include <QImage>
#include <QObject>
#include <functional>
#include <QVariantList>
#include <qqmlintegration.h>
#include "app/async.h"

class Library;

class Keepsakes : public QObject {
    Q_OBJECT
    QML_ELEMENT
    QML_UNCREATABLE("Owned by Application.")
    Q_PROPERTY(QVariantList stickers READ stickers NOTIFY stickersChanged FINAL)
public:
    explicit Keepsakes(Library &library, QObject *parent = nullptr);
    ~Keepsakes() override;
    void finish();

    Q_INVOKABLE QString note(const QString &link) const;
    // an empty text takes the note away
    Q_INVOKABLE void setNote(const QString &link, const QString &title, const QString &provider, const QString &cover, const QString &words);
    Q_INVOKABLE QVariantList findNotes(const QString &words, int limit = 5) const;

    Q_INVOKABLE QVariantList photos(const QString &link) const;
    void addPhoto(const QString &file, const QString &link, const QString &episode, double at);
    // the file itself stays
    Q_INVOKABLE QVariantList dropPhoto(const QString &file);
    Q_INVOKABLE void restorePhoto(const QVariantList &photo);

    QVariantList stickers() const { return m_stickers; }
    void countStickers();
    std::function<double(const QString &service)> fullScore;
    // x and y are shares of the page, an empty page puts it back on the sheet
    Q_INVOKABLE void stick(int id, const QString &page, double x, double y, double turn);

    Q_INVOKABLE QVariantList picks(int most) const;
    Q_INVOKABLE QStringList covers(int most) const;

    Q_INVOKABLE int issues() const;
    Q_INVOKABLE QVariantMap issue(int number) const;
    Q_INVOKABLE int months() const;
    Q_INVOKABLE QVariantMap month(int ago) const;
    Q_INVOKABLE QVariantMap span(const QDate &from, const QDate &to) const;
    Q_INVOKABLE QVariantList finished() const;
    Q_INVOKABLE QVariantMap story(const QString &link) const;

    // "" while it is looked for, and where there is none
    Q_INVOKABLE QString poster(const QString &link, const QString &title);
    // runs on a thread of its own and throws where AniList or TMDB do not answer
    std::function<QString(const QString &title, int showType, const CancelToken &cancel)> largePoster;

    Q_INVOKABLE QString lastFrame(const QString &link) const;
    void keepFrame(const QString &link, const QImage &picture);
    void moveFrame(const QString &from, const QString &to);

signals:
    void notesChanged();
    void photosChanged();
    void photoTaken(const QVariantMap &photo);
    void stickersChanged();
    void stickerEarned(const QVariantMap &sticker);
    void frameKept(const QString &link);
    void posterFound(const QString &link);

private:
    void readStickers();
    QDate firstMonday() const;
    static QString frameFile(const QString &link);

    Library &m_library;
    QVariantList m_stickers;
    bool m_counted = false;
    QHash<QString, QString> m_posters;
    CancelToken m_cancel;
    RunSet m_runs;
};
