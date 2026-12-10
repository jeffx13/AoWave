#pragma once
#include "providers/showdata.h"
#include <QAbstractListModel>
#include <QList>
#include <QSet>
#include <QString>
#include <QStringList>
#include <qqmlintegration.h>

struct DanmakuOptions {
    bool    enabled      = true;
    int     opacityPct   = 80;
    int     fontScalePct = 100;
    int     speedPct     = 100;
    int     areaPct      = 75;
    int     minWeight    = 0;
    int     maxOnScreen  = 60;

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
    // while a subtitle shows, comments leave the bottom of the picture to it
    bool avoidSubs = true;
    bool subtitleShown = false;
    // the comments are in Simplified forms (the player sets it), so a layout of the
    // other script is not reused
    bool simplify = false;

    static DanmakuOptions current();
    static void set(const DanmakuOptions &options);
};

namespace DanmakuAss {

// the share of the picture comments may use, less a shown subtitle's band
int areaPct(const DanmakuOptions &options);

// the rows the track keeps by its rules before the layout, in time order
struct Kept {
    QList<int> rows;
    int dropMode = 0, dropText = 0, dropDup = 0, dropWeight = 0, dropDensity = 0, dropWord = 0;
};
Kept keep(const QList<DanmakuComment> &comments, const DanmakuOptions &options);

// the words a comment shows, a positioned one's from its fields
QString shownText(const DanmakuComment &comment);

// the comments with their words in Simplified forms, a positioned one's shown field only
QList<DanmakuComment> simplified(QList<DanmakuComment> comments);

// empty when nothing is left to show, unless keepEmpty asks for a file that clears a shown track
QString writeFile(QList<DanmakuComment> comments, const QString &cacheKey,
                  const DanmakuOptions &options, const QString &outDir, bool keepEmpty = false);

// maxAgeDays 0 keeps files of any age, trimming by count only
void pruneCache(const QString &cacheDir, int maxAgeDays = 7);

QByteArray toXml(const QList<DanmakuComment> &comments);
QList<DanmakuComment> fromXml(const QByteArray &xml);

QList<DanmakuComment> fromVideoFile(const QString &path, const QString &ffmpeg, const QString &cacheDir);

}

// the panel's list of what the track draws, with the rest marked hidden
class DanmakuList : public QAbstractListModel {
    Q_OBJECT
    QML_ANONYMOUS
    // the list is worked out only while a view of it shows (the sidebar's and the panel's)
    Q_PROPERTY(bool active READ active NOTIFY activeChanged)
    // words, or a /pattern/, matched without case
    Q_PROPERTY(QString query READ query WRITE setQuery NOTIFY queryChanged)
    Q_PROPERTY(bool showHidden READ showHidden WRITE setShowHidden NOTIFY showHiddenChanged)
    Q_PROPERTY(bool byRating READ byRating WRITE setByRating NOTIFY byRatingChanged)
    // left out by the track's rules, listed or not
    Q_PROPERTY(int hiddenCount READ hiddenCount NOTIFY countChanged)
public:
    enum { TimeRole = Qt::UserRole, TextRole, ColorRole, WeightRole, HiddenRole };
    using QAbstractListModel::QAbstractListModel;

    void setComments(const QList<DanmakuComment> &comments);
    // a style change that leaves the rules as they were keeps the list
    void rulesChanged();

    bool active() const { return m_active; }
    // per view, so one view hiding never stops another's list; a view is only a key
    Q_INVOKABLE void setShown(QObject *view, bool shown);
    QString query() const { return m_query; }
    void setQuery(const QString &query);
    bool showHidden() const { return m_showHidden; }
    void setShowHidden(bool show);
    bool byRating() const { return m_byRating; }
    void setByRating(bool byRating);
    int count() const { return int(m_rows.size()); }
    int hiddenCount() const { return m_hiddenCount; }

    // the first row at or after a time, the count when none is, -1 while the list is not in time order
    Q_INVOKABLE int rowAt(double seconds) const;
    // a row's time in seconds, -1 past the list
    Q_INVOKABLE double timeAt(int row) const;

    int rowCount(const QModelIndex &parent = {}) const override { return parent.isValid() ? 0 : count(); }
    QVariant data(const QModelIndex &index, int role) const override;
    QHash<int, QByteArray> roleNames() const override;

signals:
    void activeChanged();
    void queryChanged();
    void showHiddenChanged();
    void byRatingChanged();
    void countChanged();

private:
    void setActive(bool active);
    void rebuild(bool rules);

    QList<DanmakuComment> m_comments;
    QSet<const QObject *> m_views;
    QStringList m_texts;
    // folded for the search, so either script finds a comment
    QStringList m_searchTexts;
    QList<bool> m_hidden;
    QList<int> m_rows;
    QStringList m_rulesKey;
    QString m_query;
    int m_hiddenCount = 0;
    bool m_active = false, m_showHidden = false, m_byRating = false;
    bool m_stale = false, m_rulesStale = false;
};
