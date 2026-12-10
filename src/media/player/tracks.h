#pragma once
#include "providers/showdata.h"
#include <QAbstractListModel>
#include <QHash>
#include <algorithm>
#include <qqmlintegration.h>
#include <QList>
#include <QString>
#include <QStringList>

class TrackListModel : public QAbstractListModel {
    Q_OBJECT
    QML_ANONYMOUS
    Q_PROPERTY(int currentIndex READ currentIndex WRITE setCurrentIndex NOTIFY currentIndexChanged)
    Q_PROPERTY(int secondaryIndex READ secondaryIndex WRITE setSecondaryIndex NOTIFY secondaryIndexChanged)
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

    int secondaryIndex() const { return m_secondaryIndex; }
    void setSecondaryIndex(int index) {
        if (index == m_secondaryIndex) return;
        if (index >= 0 && !isValidIndex(index)) return;
        m_secondaryIndex = index;
        emit secondaryIndexChanged();
    }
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

    // a clarity this account cannot play: listed, never selected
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

    void append(int64_t id, const QString &title, const QString &lang = "", bool derived = false) {
        const int row = m_rows.size();
        beginInsertRows(QModelIndex(), row, row);
        m_rows.append({Track(QUrl(), title, lang), id, derived});
        m_indexById[id] = row;
        endInsertRows();
        emit countChanged();
        if (id == m_currentId) setCurrentIndex(row);
    }

    void updateById(int64_t id, const QString &title, bool derived = false) {
        int idx = indexForId(id);
        if (idx < 0) return;
        Row &row = m_rows[idx];
        if (row.track.title == title && row.derived == derived) return;
        row.derived = derived;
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

        const int64_t currentId   = idForIndex(m_currentIndex);
        const int64_t secondaryId = idForIndex(m_secondaryIndex);
        beginResetModel();
        m_rows = std::move(sorted);
        reindex();
        m_currentIndex = currentId != 0 ? m_indexById.value(currentId, m_currentIndex) : m_currentIndex;
        m_secondaryIndex = secondaryId != 0 ? m_indexById.value(secondaryId, m_secondaryIndex) : m_secondaryIndex;
        endResetModel();
        emit currentIndexChanged();
        emit secondaryIndexChanged();
    }

    QList<int> heights() const {
        QList<int> out;
        out.reserve(m_rows.size());
        for (const Row &row : m_rows) out.append(row.track.height);
        return out;
    }

    void removeById(int64_t id) {
        const int row = indexForId(id);
        if (row < 0) return;
        beginRemoveRows(QModelIndex(), row, row);
        m_rows.removeAt(row);
        reindex();
        endRemoveRows();
        const auto follow = [row](int &index) {
            if (index == row) { index = -1; return true; }
            if (index > row) { --index; return true; }
            return false;
        };
        if (follow(m_currentIndex)) emit currentIndexChanged();
        if (follow(m_secondaryIndex)) emit secondaryIndexChanged();
        emit countChanged();
    }

    void clear() {
        beginResetModel();
        m_rows.clear();
        m_indexById.clear();
        m_indexByUrl.clear();
        m_currentIndex = -1;
        m_secondaryIndex = -1;
        m_currentId = 0;
        m_nextProvisional = -2;
        endResetModel();
        emit currentIndexChanged();
        emit secondaryIndexChanged();
        emit countChanged();
    }

    int rowCount(const QModelIndex &parent = QModelIndex()) const override {
        return parent.isValid() ? 0 : m_rows.size();
    }

    enum Role { LockedRole = Qt::UserRole + 1, LangRole, IdRole };
    QVariant data(const QModelIndex &index, int role = Qt::DisplayRole) const override {
        if (!isValidIndex(index.row())) return {};
        const Row &row = m_rows.at(index.row());
        switch (role) {
        case Qt::DisplayRole: return row.track.title;
        case LockedRole:      return row.locked;
        case LangRole:        return row.track.lang;
        case IdRole:          return qint64(row.id);
        }
        return {};
    }

    QHash<int, QByteArray> roleNames() const override {
        return {{Qt::DisplayRole, "name"}, {LockedRole, "locked"}, {LangRole, "lang"}, {IdRole, "trackId"}};
    }

    int indexOf(const QUrl &url) const {
        return url.isEmpty() ? -1 : m_indexByUrl.value(url, -1);
    }

signals:
    void currentIndexChanged();
    void secondaryIndexChanged();
    void countChanged();

private:
    struct Row {
        Track   track;
        int64_t id = -1;
        bool    derived = false;
        bool    locked = false;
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
    int m_secondaryIndex = -1;
    int64_t m_currentId = 0;
    int64_t m_nextProvisional = -2;
};

// tracks/<show> in settings.ini, fields split by 0x1f; 3, 4 and 8 are older builds' and stay empty
struct TrackPrefs {
    QString subtitleTitle;
    QString audioTitle;
    bool    subtitlesVisible = false;
    int     audioIndex = -1;
    QString secondarySubtitleTitle;
    int     subtitleIndex = -1;
    double  subDelay = 0;
    double  audioDelay = 0;
    // -1 follows Show danmaku in Settings, 0 off, 1 on
    int     danmaku = -1;

    static TrackPrefs parse(const QString &stored);
    QString toString() const;

    static int pickVideo(const QList<int> &heights, int savedHeight, int savedWithin);
    static int pickAudio(const QStringList &titles, const QString &savedTitle, int savedRank);
};

namespace TrackLanguage {
QString codes(const QString &language);
bool matches(const QString &trackLang, const QString &trackTitle, const QStringList &codes);
int pick(const QList<Track> &tracks, const QStringList &wanted);
}
