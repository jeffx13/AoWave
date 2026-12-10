#pragma once
#include "app/async.h"
#include "media/player/cues.h"
#include "media/player/lookup.h"
#include "media/player/subtitlesearch.h"
#include "media/player/tracks.h"
#include <QAbstractListModel>
#include <QMap>
#include <QUrl>
#include <array>
#include <qqmlintegration.h>

class Subtitles;

struct Subtitle {
    // the video's own subtitles are taken to fit it, added ones are retimed to
    enum Origin { InVideo, Site, File, Found };
    // ByMpv means the app cannot read it, so mpv does
    enum State { Unread, Reading, Read, ByMpv, Failed };

    qint64  id = 0;
    Origin  origin = InVideo;
    State   state = Unread;
    // the site's or the file's own words
    QString title;
    QString lang;
    // where a Found one is from, its author and its release, split by tabs
    QString release;
    QUrl    url;
    QString codec;
    // ffmpeg's number of it in a video on disk
    int     stream = -1;
    // mpv's number of it, 0 while mpv does not have it
    qint64  track = 0;
    bool    forced = false;
    bool    preferred = false;
    bool    picture = false;
    bool    styled = false;
    QList<Cue> cues;
    // a file of a styled one's lines that belong to a place in the picture
    QString signs;
    double  delay = 0;
    // by the user, now or in an earlier episode
    bool    delayed = false;
    CueFit  fit;
    // on this very video, where a kept fit can be another server's
    bool    measured = false;
    // the other half of a file with two languages
    qint64  half = 0;

    bool added() const { return origin == File || origin == Found; }
};

class SubtitleSlot : public QObject {
    Q_OBJECT
    QML_ANONYMOUS
    Q_PROPERTY(qint64  trackId READ trackId NOTIFY changed)
    Q_PROPERTY(QString name    READ name    NOTIFY changed)
    Q_PROPERTY(QString detail  READ detail  NOTIFY changed)
    Q_PROPERTY(double  delay   READ delay   WRITE setDelay NOTIFY changed)
    // how far it was moved by itself to fit the other subtitle
    Q_PROPERTY(double  moved   READ moved   NOTIFY changed)
    // the font its letters need in a list, empty where the app's own does
    Q_PROPERTY(QString family  READ family  NOTIFY changed)
public:
    SubtitleSlot(Subtitles &subtitles, int slot);
    qint64  trackId() const;
    QString name() const;
    QString detail() const;
    double  delay() const;
    double  moved() const;
    QString family() const;
    void    setDelay(double seconds);
signals:
    void changed();
private:
    Subtitles &m_subtitles;
    int m_slot;
};

class SubtitleLines : public QAbstractListModel {
    Q_OBJECT
    QML_ANONYMOUS
    Q_PROPERTY(int     count   READ count   NOTIFY countChanged)
    Q_PROPERTY(int     current READ current NOTIFY currentChanged)
    Q_PROPERTY(QString filter  READ filter  WRITE setFilter NOTIFY filterChanged)
    // the reason for an empty list, in words
    Q_PROPERTY(QString none    READ none    NOTIFY noneChanged)
public:
    enum Role { TimeRole = Qt::UserRole + 1, FirstRole, SecondRole };
    using QAbstractListModel::QAbstractListModel;

    int count() const { return int(m_shown.size()); }
    int current() const { return m_current; }
    QString filter() const { return m_filter; }
    void setFilter(const QString &filter);
    void setLines(const QList<Cue> &first, const QList<Cue> &second);
    void setTime(double seconds);
    QString none() const { return m_none; }
    void setNone(const QString &why) { if (std::exchange(m_none, why) != why) emit noneChanged(); }

    int rowCount(const QModelIndex &parent = {}) const override { return parent.isValid() ? 0 : count(); }
    QVariant data(const QModelIndex &index, int role) const override;
    QHash<int, QByteArray> roleNames() const override;

signals:
    void countChanged();
    void currentChanged();
    void filterChanged();
    void noneChanged();

private:
    struct Line {
        double  start = 0;
        QString first, second;
        bool operator==(const Line &) const = default;
    };
    QList<Line> m_lines;
    // the rows of m_lines the filter leaves
    QList<int> m_shown;
    QString m_filter, m_none;
    double m_time = 0;
    int m_current = -1;
    void show();
    bool matches(const Line &line) const;
};

class Subtitles : public QAbstractListModel {
    Q_OBJECT
    QML_ANONYMOUS
    Q_PROPERTY(int            count   READ count   NOTIFY countChanged)
    Q_PROPERTY(SubtitleSlot*  first   READ first   CONSTANT)
    Q_PROPERTY(SubtitleSlot*  second  READ second  CONSTANT)
    Q_PROPERTY(SubtitleLines* lines   READ lines   CONSTANT)
    Q_PROPERTY(Lookup*        lookup  READ lookup  CONSTANT)
    Q_PROPERTY(bool           visible READ visible WRITE setVisible NOTIFY visibleChanged)
    // the second line is unreadable until a pause
    Q_PROPERTY(bool           blurred READ blurred WRITE setBlurred NOTIFY blurredChanged)
    // the language being looked for, or not found, in words
    Q_PROPERTY(QString        search  READ search  NOTIFY searchChanged)
    Q_PROPERTY(bool           looking READ looking NOTIFY searchChanged)
public:
    enum Role { IdRole = Qt::UserRole + 1, NameRole, DetailRole, SlotRole, FailedRole };

    explicit Subtitles(QObject *parent = nullptr);
    ~Subtitles() override;

    int count() const { return int(m_rows.size()); }
    SubtitleSlot *first() { return &m_first; }
    SubtitleSlot *second() { return &m_second; }
    SubtitleLines *lines() { return &m_list; }
    Lookup *lookup() { return &m_lookup; }
    bool visible() const { return m_visible; }
    void setVisible(bool visible);
    bool blurred() const;
    void setBlurred(bool blurred);
    QString search() const { return m_search; }
    bool looking() const { return m_looking; }

    // slot 1 or 2 picks that line, 0 is a row click that toggles or picks by language
    Q_INVOKABLE void pick(qint64 id, int slot = 0);
    Q_INVOKABLE void swap();
    Q_INVOKABLE void clear();
    Q_INVOKABLE void toggle();
    // the line before (-1), this one again (0) or the next (1)
    Q_INVOKABLE void stepLine(int offset);
    // how soon a second press counts from where the first one goes; tests shorten it
    static inline int quickStepMs = 700;
    // shown clear while held, however blurred
    Q_INVOKABLE void hold(bool on);
    Q_INVOKABLE QString nameOf(qint64 id) const;
    // the word around a character of a line of slot 0 or 1, as {from, length}
    Q_INVOKABLE QVariantMap wordAt(const QString &text, int at, int slot) const;
    Q_INVOKABLE void lookUp(const QString &text, int at, int slot);
    Q_INVOKABLE void lookUpInList(const QString &text, int at, int slot, const QString &other);
    // a file or address of the user's, or one found for the video, as a click on its row
    qint64 open(const QUrl &url, const QString &title, const QString &lang, const QString &release = {}, int slot = 0);
    // 3 while both languages of the file are on
    int slotOf(const QUrl &url) const;
    // on the line asked for, or on either for 0
    bool isOn(const QUrl &url, int slot) const { const int on = slotOf(url); return slot == 0 ? on != 0 : (on & slot) != 0; }
    int indexOf(qint64 id) const;
    // a file of the user's or a found one that was on when the episode was last left
    struct Kept {
        int     slot = 1;
        QString path, title, lang, release;
        double  delay = 0;
        CueFit  fit;
    };
    // parses what Choice::episodeSubtitles holds
    static QList<Kept> readKept(const QString &stored);

    // the show whose saved picks count, and the episode with files of its own
    void setShow(const QString &key);
    void setEpisode(const QString &key) { m_episodeKey = key; }
    // what to look for elsewhere, and whether to
    void setHints(const SubDl::Hints &hints, bool fetches);
    // whether the bottom has text already, the picture's own or a picture subtitle's
    bool pictured() const { return (at(0) && at(0)->picture) || (at(1) && at(1)->picture); }
    // the show's saved picks; the player saves them on prefsChanged
    TrackPrefs &prefs() { return m_saved; }
    const TrackPrefs &prefs() const { return m_saved; }
    void closeFile();
    // video is the file's path when it is on this disk
    void fileLoaded(const QList<Track> &site, const QString &video, const QMap<QString, QString> &headers);
    // the whole list of what the video itself holds
    void setVideoTracks(const QList<Subtitle> &tracks);
    void setAudioLanguage(const QString &lang);
    // mpv.conf's slang, for when Settings names no language
    void setFallbackLanguage(const QString &lang) { m_fallbackLanguage = lang; }
    void setTime(double seconds);
    void setPaused(bool paused);
    void mpvHas(const QUrl &file, qint64 track, const QString &codec);
    void mpvRefused(const QUrl &file);
    void mpvReads(qint64 track, const QList<Cue> &cues);
    void setDelay(int slot, double seconds);

    // what mpv has to show or read out, the most important first
    struct Need {
        qint64 track = 0;
        QUrl   file;
        bool   drawn = false;
        // it stays where it was put, whatever the size and place of subtitles
        bool   sign = false;
        double delay = 0;
        bool operator==(const Need &) const = default;
    };
    QList<Need> needs() const;

    const QList<Cue> &now(int slot) const { return m_now[slot]; }
    const QList<Cue> &all(int slot) const { return m_lines[slot]; }
    bool two() const { return m_on[1] != 0; }
    bool any() const { return m_on[0] != 0; }
    qint64 idAt(int slot) const { return m_on[slot]; }
    const Subtitle *at(int slot) const { return find(m_on[slot]); }
    void tellNone();
    const Subtitle *row(int index) const { return index >= 0 && index < m_rows.size() ? &m_rows[index] : nullptr; }
    bool veiled() const { return two() && blurred() && !m_paused && !m_held; }

    int rowCount(const QModelIndex &parent = {}) const override { return parent.isValid() ? 0 : count(); }
    QVariant data(const QModelIndex &index, int role) const override;
    QHash<int, QByteArray> roleNames() const override;

    static QString codecName(const QString &codec);

signals:
    void countChanged();
    // which two are on, or what is known of them
    void slotsChanged();
    void visibleChanged();
    void blurredChanged();
    void searchChanged();
    void nowChanged();
    void needsChanged();
    void prefsChanged();
    void seekWanted(double seconds);
    void said(const QString &text);

private:
    struct Wish {
        QString lang;
        TrackPrefs::Pick pick = {};
        // the row it was picked by hand, in this file
        qint64 row = 0;
        bool forced = false;
    };
    QList<Subtitle> m_rows;
    std::array<qint64, 2> m_on{};
    // the rows behind the show's saved picks, for this file only
    std::array<qint64, 2> m_pickedRow{};
    // the two that were on when a click put one of no known language there
    std::array<qint64, 2> m_before{};
    std::array<QList<Cue>, 2> m_lines, m_now;
    SubtitleSlot m_first{*this, 0}, m_second{*this, 1};
    SubtitleLines m_list;
    Lookup m_lookup;
    double m_lookedUpAt = 0;
    TrackPrefs m_saved;
    SubDl::Hints m_hints;
    bool m_fetches = false;
    QList<Kept> m_kept;
    QMap<QString, QString> m_headers;
    QString m_showKey, m_episodeKey;
    QString m_video, m_audioLanguage, m_fallbackLanguage, m_search;
    bool m_loaded = false;
    bool m_visible = true;
    bool m_paused = false;
    bool m_held = false;
    // both keep the same time, so a delay of the first moves the second along
    bool m_linked = false;
    double m_time = 0;
    // no line begins or ends between these
    double m_from = 0, m_until = 0;
    double m_stepped = -1;
    qint64 m_steppedAtMs = 0;
    qint64 m_nextId = -1;
    QList<Need> m_neededBefore;

    // changes with the file, so that what was read for the one before is dropped
    quint64 m_file = 0;
    CancelToken m_cancel;
    RunSet m_runs;

    QStringList m_lookedFor;
    // when a search found nothing, by episode and language
    QHash<QString, qint64> m_missedAt;
    bool m_looking = false;
    void lookForMissing();
    void takeFound(const FoundSubtitle &found, const QString &lang);
    void setSearch(const QString &text);

    // its language and where it is from
    QString kindOf(const Subtitle &row) const;
    Subtitle *find(qint64 id);
    const Subtitle *find(qint64 id) const;
    int slotOf(qint64 id) const { return id == 0 ? 0 : id == m_on[0] ? 1 : id == m_on[1] ? 2 : 0; }
    void add(Subtitle row, int at = -1);

    QString ownLanguage() const;
    QString showLanguage() const;
    QString languageOf(const QString &text, int slot) const;
    // what the two lines should be; saved = false leaves out the show's picks
    QList<Wish> wishes(bool saved = true) const;
    static bool partial(const Subtitle &row);
    int match(const Wish &wish, qint64 taken) const;
    const Subtitle *keptRow(const Kept &kept) const;
    void choose();
    std::array<qint64, 2> halves(const Subtitle &row) const;
    // the user's own pick, which the show and the episode keep
    void apply(std::array<qint64, 2> ids);
    // once read, a hand pick takes its language's line; two languages give both or the missing one
    void settle(qint64 id);
    void show(const std::array<qint64, 2> &ids);
    void loadKept();
    void saveKept();

    bool extractable(const Subtitle &row) const;
    void read(qint64 id);
    void take(qint64 id, bool fetched, const CueSheet &sheet);
    // a read subtitle that came with the video, to judge whether others fit
    const Subtitle *reference(qint64 but);
    void lineUp();
    void arrange();
    bool drawnByMpv(const Subtitle &row) const;
    void tellNeeds();
};
