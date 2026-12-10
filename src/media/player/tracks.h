#pragma once
#include "providers/showdata.h"
#include <QAbstractListModel>
#include <QHash>
#include <algorithm>
#include <qqmlintegration.h>
#include <QList>
#include <QMap>
#include <QString>
#include <QStringList>

class TrackListModel : public QAbstractListModel {
    Q_OBJECT
    QML_ANONYMOUS
    Q_PROPERTY(int currentIndex READ currentIndex WRITE setCurrentIndex NOTIFY currentIndexChanged)
    Q_PROPERTY(int count        READ count                                NOTIFY countChanged)
public:
    Track *at(int index) {
        return isValidIndex(index) ? &m_rows[index].track : nullptr;
    }
    const Track *at(int index) const {
        return isValidIndex(index) ? &m_rows[index].track : nullptr;
    }

    int count() const { return m_rows.size(); }
    bool isValidIndex(int index) const { return index >= 0 && index < m_rows.size(); }

    int currentIndex() const { return m_currentIndex; }

    void setCurrentIndex(int index) {
        if (index == m_currentIndex) return;
        if (index >= 0 && !isValidIndex(index)) return;
        m_currentIndex = index;
        emit currentIndexChanged();
    }
    void setCurrentId(int64_t id) {
        m_currentId = id;
        int idx = indexForId(id);
        if (idx >= 0) setCurrentIndex(idx);
    }

    // after a pick that mpv refused
    void backToPlaying() { setCurrentIndex(indexForId(m_currentId)); }

    [[nodiscard]] int64_t idForIndex(int index) const { return isValidIndex(index) ? m_rows[index].id : 0; }
    [[nodiscard]] int indexForId(int64_t id) const { return m_indexById.value(id, -1); }

    static bool isRealId(int64_t id) { return id > 0; }
    [[nodiscard]] bool hasRealId(int index) const { return isRealId(idForIndex(index)); }

    void setId(const QUrl &url, int64_t id) {
        int idx = indexOf(url);
        if (idx < 0) return;
        const int64_t oldId = m_rows[idx].id;
        if (oldId != id && m_indexById.value(oldId, -1) == idx) m_indexById.remove(oldId);
        m_rows[idx].id = id;
        m_indexById[id] = idx;
        if (id == m_currentId) setCurrentIndex(idx);
    }

    bool hasFinalTitle(int64_t id) const {
        const Row *row = rowForId(id);
        return row && !row->track.title.isEmpty() && !row->derived;
    }

    bool isDerivedTitle(int64_t id) const {
        const Row *row = rowForId(id);
        return row && row->derived;
    }

    bool append(const QUrl &url, const QString &title, const QString &lang = "", int height = 0) {
        if (indexOf(url) >= 0) return false;
        const int row = m_rows.size();
        beginInsertRows(QModelIndex(), row, row);
        Track track(url, title, lang);
        track.height = height;
        const int64_t provisionalId = m_nextProvisional--;
        m_rows.append({track, provisionalId, title.isEmpty()});
        m_indexById[provisionalId] = row;
        m_indexByUrl[url] = row;
        endInsertRows();
        emit countChanged();
        if (provisionalId == m_currentId) setCurrentIndex(row);
        return true;
    }

    // a clarity this account cannot play, listed but never selected
    void appendLocked(const QString &title, int height) {
        const int row = m_rows.size();
        beginInsertRows(QModelIndex(), row, row);
        Track track(QUrl(), title);
        track.height = height;
        const int64_t provisionalId = m_nextProvisional--;
        m_rows.append({track, provisionalId, false, true});
        m_indexById[provisionalId] = row;
        endInsertRows();
        emit countChanged();
    }
    bool isLocked(int index) const { return isValidIndex(index) && m_rows[index].locked; }

    void append(int64_t id, const QString &title, const QString &lang = "", bool derived = false, const QString &shown = {}) {
        const int row = m_rows.size();
        beginInsertRows(QModelIndex(), row, row);
        m_rows.append({Track(QUrl(), title, lang), id, derived, false, shown});
        m_indexById[id] = row;
        endInsertRows();
        emit countChanged();
        if (id == m_currentId) setCurrentIndex(row);
    }

    void updateById(int64_t id, const QString &title, bool derived = false, const QString &shown = {}) {
        int idx = indexForId(id);
        if (idx < 0) return;
        Row &row = m_rows[idx];
        if (row.track.title == title && row.derived == derived && row.shown == shown) return;
        row.derived = derived;
        row.shown = shown;
        row.track.title = title;
        const auto modelIdx = index(idx);
        emit dataChanged(modelIdx, modelIdx);
    }

    void setStats(int64_t id, int height, double fps, int bitrate) {
        int idx = indexForId(id);
        if (idx < 0) return;
        Track &track = m_rows[idx].track;
        track.height  = height;
        track.fps     = fps;
        track.bitrate = bitrate;
    }

    void sortByQuality(bool video) {
        if (m_rows.size() < 2) return;
        QList<Row> sorted = m_rows;
        std::stable_sort(sorted.begin(), sorted.end(), [video](const Row &a, const Row &b) {
            if (a.locked != b.locked) return b.locked;
            if (video) {
                if (a.track.height != b.track.height) return a.track.height > b.track.height;
                if (a.track.fps    != b.track.fps)    return a.track.fps    > b.track.fps;
            }
            return a.track.bitrate > b.track.bitrate;
        });
        bool changed = false;
        for (int i = 0; i < sorted.size() && !changed; ++i)
            changed = sorted.at(i).id != m_rows.at(i).id;
        if (!changed) return;

        const int64_t currentId = idForIndex(m_currentIndex);
        beginResetModel();
        m_rows = std::move(sorted);
        reindex();
        m_currentIndex = currentId != 0 ? m_indexById.value(currentId, m_currentIndex) : m_currentIndex;
        endResetModel();
        emit currentIndexChanged();
    }

    QList<int> heights() const {
        QList<int> out;
        out.reserve(m_rows.size());
        for (const Row &row : m_rows) out.append(row.track.height);
        return out;
    }

    void clear() {
        beginResetModel();
        m_rows.clear();
        m_indexById.clear();
        m_indexByUrl.clear();
        m_currentIndex = -1;
        m_currentId = 0;
        m_nextProvisional = -2;
        endResetModel();
        emit currentIndexChanged();
        emit countChanged();
    }

    int rowCount(const QModelIndex &parent = QModelIndex()) const override {
        return parent.isValid() ? 0 : m_rows.size();
    }

    enum Role { LockedRole = Qt::UserRole + 1, IdRole };
    QVariant data(const QModelIndex &index, int role = Qt::DisplayRole) const override {
        if (!isValidIndex(index.row())) return {};
        const Row &row = m_rows.at(index.row());
        switch (role) {
        case Qt::DisplayRole: return row.shown.isEmpty() ? row.track.title : row.shown;
        case LockedRole:      return row.locked;
        case IdRole:          return qint64(row.id);
        }
        return {};
    }

    QHash<int, QByteArray> roleNames() const override {
        return {{Qt::DisplayRole, "name"}, {LockedRole, "locked"}, {IdRole, "trackId"}};
    }

    int indexOf(const QUrl &url) const {
        return url.isEmpty() ? -1 : m_indexByUrl.value(url, -1);
    }

signals:
    void currentIndexChanged();
    void countChanged();

private:
    struct Row {
        Track   track;
        int64_t id = -1;
        bool    derived = false;
        bool    locked = false;
        // what the lists show; title stays what saved picks match
        QString shown;
    };

    const Row *rowForId(int64_t id) const {
        const int idx = indexForId(id);
        return idx >= 0 ? &m_rows[idx] : nullptr;
    }

    void reindex() {
        m_indexById.clear();
        m_indexByUrl.clear();
        for (int i = 0; i < m_rows.size(); ++i) {
            m_indexById[m_rows[i].id] = i;
            if (!m_rows[i].track.url.isEmpty()) m_indexByUrl[m_rows[i].track.url] = i;
        }
    }

    QList<Row> m_rows;
    QHash<int64_t, int> m_indexById;
    QHash<QUrl, int>    m_indexByUrl;
    int m_currentIndex = -1;
    int64_t m_currentId = 0;
    int64_t m_nextProvisional = -2;
};

// Choice::Tracks, as JSON that holds only what differs from these
struct TrackPrefs {
    // one of the two subtitles, by what the next episode's has in common with it
    struct Pick {
        QString title, lang;
        int     index = -1;
        // from SubDL or Jimaku, whatever the site has in this language
        bool    found = false;
        bool    off = false;
        bool isSet() const { return !title.isEmpty() || !lang.isEmpty() || index >= 0; }
    };
    Pick    first, second;
    QString audioTitle;
    bool    subtitlesVisible = true;
    int     audioIndex = -1;
    double  audioDelay = 0;
    // -1 follows Show danmaku in Settings, 0 off, 1 on
    int     danmaku = -1;
    // per language, the release last taken from elsewhere, which next episodes try first
    QMap<QString, QString> releases;
    // per language, how many seconds later the show's subtitles were set
    QMap<QString, double> delays;
    struct Frame {
        // empty for the whole picture and for the video's own shape
        QString fit, aspect;
        int     zoom = 100, rotate = 0;
        bool    deinterlace = false;
        // black that comes as grey made black again, and black bars in the picture itself cut off
        bool    greyBlacks = false, bars = false;
        bool operator==(const Frame &) const = default;
    };
    Frame   frame;
    // shows elsewhere whose danmaku is on, with how much higher their episode numbers run
    struct Comments {
        QString from, show;
        int     offset = 0;
        bool operator==(const Comments &) const = default;
    };
    QList<Comments> comments;
    // the site's own switched off beside them
    bool    ownOff = false;
    // shows elsewhere (Comments::from) the user switched off, which never come on by themselves
    QStringList refused;

    static TrackPrefs parse(const QString &stored);
    QString toString() const;

    static int pickVideo(const QList<int> &heights, int savedHeight, int savedWithin);
    static int pickAudio(const QStringList &titles, const QString &savedTitle, int savedRank);
};

namespace TrackLanguage {
QString codes(const QString &language);
QString displayName(const QString &code);
// one short code for every way a language is named, "zh" where the script is not said
QString of(const QString &lang, const QString &title = {});
// from the end of a subtitle file's name (Show.S01E02.ja), empty when it names none
QString ofFile(const QString &name);
bool same(const QString &one, const QString &other);
// what a subtitle is said to be in, unless its words tell another language
QString truer(const QString &said, const QString &told);
// the Windows font for letters whose shapes differ between languages, empty for the rest
QString fontFamily(const QString &code);
// a subtitle's title with its language, not repeated if the title has it
QString label(const QString &title, const QString &lang);
}
