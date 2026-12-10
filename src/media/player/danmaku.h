#pragma once
#include "providers/showdata.h"
#include <QAbstractListModel>
#include <QList>
#include <QSet>
#include <QString>
#include <QStringList>
#include <array>
#include <qqmlintegration.h>

struct DanmakuOptions {
    bool    enabled      = true;
    int     opacityPct   = 80;
    int     fontScalePct = 100;
    int     speedPct     = 100;
    int     areaPct      = 75;
    // the most on screen at once, 0 for all that fit
    int     atOnce       = 0;
    // by DanmakuSite
    std::array<int, kDanmakuSites> minLikes{};
    int     minWeight    = 0;

    QString font         = QStringLiteral("Microsoft YaHei");
    bool    bold         = false;
    int     outline      = 1;

    bool blockScroll = false;
    bool blockTop    = false;
    bool blockBottom = false;
    bool blockColour = false;
    bool blockRepeat = true;
    // mode 7, positioned comments
    bool blockSpecial = false;
    // each a word, or a /pattern/, matched without case
    QStringList blockWords;
    bool avoidSubs = true;
    int  subtitlesShown = 0;
    // raised above text burnt into the picture
    bool subtitlesRaised = false;
    // how much of the picture's width and height shows where the player cuts it
    QSizeF shown{1, 1};
    // the player sets both, so a layout of other forms or sources is not reused
    bool    simplify = false;
    QString mix;

    static DanmakuOptions current();
    static void set(const DanmakuOptions &options);
};

namespace DanmakuAss {

// the share of the picture comments may use, less a shown subtitle's band
int areaPct(const DanmakuOptions &options);

// about how many comments of eight characters the area holds at once
int room(const DanmakuOptions &options);

// the rows left by the rules, the best liked first, which is the order they get their places in
struct Kept {
    QList<int> rows;
    int dropMode = 0, dropText = 0, dropDup = 0, dropLikes = 0, dropLevel = 0, dropWord = 0;
};
Kept keep(const QList<DanmakuComment> &comments, const DanmakuOptions &options);

QString shownText(const DanmakuComment &comment);

// in a positioned comment only the shown field changes
QList<DanmakuComment> simplified(QList<DanmakuComment> comments);

// the rows that got a place, of so many comments
struct Written {
    QString path;
    QList<int> rows;
    qsizetype of = 0;
};
// no path when nothing would show, unless keepEmpty wants a file that clears the track
Written writeFile(const QList<DanmakuComment> &comments, const QString &cacheKey,
                  const DanmakuOptions &options, const QString &outDir, bool keepEmpty = false);

// maxAgeDays 0 keeps files of any age, trimming by count only
void pruneCache(const QString &cacheDir, int maxAgeDays = 7);

QByteArray toXml(const QList<DanmakuComment> &comments);
QList<DanmakuComment> fromXml(const QByteArray &xml);

QList<DanmakuComment> fromVideoFile(const QString &path, const QString &ffmpeg, const QString &cacheDir);

}

class DanmakuList : public QAbstractListModel {
    Q_OBJECT
    QML_ANONYMOUS
    // filled only while a view shows it, the sidebar's or the panel's
    // words, or a /pattern/, matched without case
    Q_PROPERTY(QString query READ query WRITE setQuery NOTIFY queryChanged)
    Q_PROPERTY(bool showHidden READ showHidden WRITE setShowHidden NOTIFY showHiddenChanged)
    Q_PROPERTY(bool byLikes READ byLikes WRITE setByLikes NOTIFY byLikesChanged)
    Q_PROPERTY(int total READ total NOTIFY countChanged)
    // not drawn by the track, listed or not
    Q_PROPERTY(int hiddenCount READ hiddenCount NOTIFY countChanged)
public:
    enum { TimeRole = Qt::UserRole, TextRole, ColorRole, LikesRole, HiddenRole };
    using QAbstractListModel::QAbstractListModel;

    void setComments(const QList<DanmakuComment> &comments);
    // until setDrawn is called, no comment is hidden
    void setDrawn(const QList<int> &rows, qsizetype of);

    bool active() const { return m_active; }
    // per view, so one view hiding never stops another's list; a view is only a key
    Q_INVOKABLE void setShown(QObject *view, bool shown);
    QString query() const { return m_query; }
    void setQuery(const QString &query);
    bool showHidden() const { return m_showHidden; }
    void setShowHidden(bool show);
    bool byLikes() const { return m_byLikes; }
    void setByLikes(bool byLikes);
    int count() const { return int(m_rows.size()); }
    int total() const { return int(m_comments.size()); }
    int hiddenCount() const { return m_hiddenCount; }

    // first row at or after a time, the count if none, -1 while not in time order
    Q_INVOKABLE int rowAt(double seconds) const;
    // a row's time in seconds, -1 past the list
    Q_INVOKABLE double timeAt(int row) const;

    int rowCount(const QModelIndex &parent = {}) const override { return parent.isValid() ? 0 : count(); }
    QVariant data(const QModelIndex &index, int role) const override;
    QHash<int, QByteArray> roleNames() const override;

signals:
    void queryChanged();
    void showHiddenChanged();
    void byLikesChanged();
    void countChanged();

private:
    void setActive(bool active);
    void rebuild();

    QList<DanmakuComment> m_comments;
    QSet<const QObject *> m_views;
    QStringList m_texts;
    // folded for the search, so either script finds a comment
    QStringList m_searchTexts;
    QList<bool> m_hidden;
    QList<int> m_rows;
    QString m_query;
    int m_hiddenCount = 0;
    bool m_active = false, m_showHidden = false, m_byLikes = false, m_stale = false;
};
