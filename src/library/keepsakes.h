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
    // newest first, {id, kind, why, link, title, cover, at, page, x, y, turn}; page "" on the sheet
    Q_PROPERTY(QVariantList stickers READ stickers NOTIFY stickersChanged FINAL)
public:
    explicit Keepsakes(Library &library, QObject *parent = nullptr);
    ~Keepsakes() override;
    void finish();

    Q_INVOKABLE QString note(const QString &link) const;
    // an empty text takes the note away
    Q_INVOKABLE void setNote(const QString &link, const QString &title, const QString &provider, const QString &cover, const QString &words);
    // {link, title, provider, cover, text}, the text cut round the words
    Q_INVOKABLE QVariantList findNotes(const QString &words, int limit = 5) const;

    // {file, episode, at, taken} of a show's screenshots still on disk, newest first
    Q_INVOKABLE QVariantList photos(const QString &link) const;
    void addPhoto(const QString &file, const QString &link, const QString &episode, double at);
    // off the show's page while the file stays; returns what restorePhoto needs
    Q_INVOKABLE QVariantList dropPhoto(const QString &file);
    Q_INVOKABLE void restorePhoto(const QVariantList &photo);

    QVariantList stickers() const { return m_stickers; }
    void countStickers();
    std::function<double(const QString &service)> fullScore;
    // x and y are shares of the page; an empty page puts it back on the sheet
    Q_INVOKABLE void stick(int id, const QString &page, double x, double y, double turn);

    // {link, title, provider, cover, planned, at}, unordered, of Planned and month-idle begun shows
    Q_INVOKABLE QVariantList picks(int most) const;
    Q_INVOKABLE QStringList covers(int most) const;

    // the weekly magazine's issues so far, one for each whole week since the first
    Q_INVOKABLE int issues() const;
    // span() of the issue's week, its number, and before, the seconds of the week before
    Q_INVOKABLE QVariantMap issue(int number) const;
    // months back to the first watched; month(ago) is its span() with photos and stickers
    Q_INVOKABLE int months() const;
    Q_INVOKABLE QVariantMap month(int ago) const;
    // days holds each day's seconds, all every show watched, shows the eight most watched
    Q_INVOKABLE QVariantMap span(const QDate &from, const QDate &to) const;
    // {link, title, provider, cover, at} of shows whose last episode was watched, latest first
    Q_INVOKABLE QVariantList finished() const;
    // {from, to, days, seconds, episodes, late, score, full, note, photos} of one show
    Q_INVOKABLE QVariantMap story(const QString &link) const;

    // a show's poster larger than its site has it; "" while that is looked for, or for none
    Q_INVOKABLE QString poster(const QString &link, const QString &title);
    // asks AniList or TMDB, in a thread of its own; it throws where they do not answer
    std::function<QString(const QString &title, int showType, const CancelToken &cancel)> largePoster;

    // the picture an episode of the show was left at, or ""
    Q_INVOKABLE QString lastFrame(const QString &link) const;
    void keepFrame(const QString &link, const QImage &picture);
    void moveFrame(const QString &from, const QString &to);

signals:
    void notesChanged();
    void photosChanged();
    // {file, link, episode, at}, just taken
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
