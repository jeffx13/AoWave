#pragma once
#include "app/async.h"
#include "media/player/cues.h"
#include <QAbstractListModel>
#include <QFutureWatcher>
#include <QList>
#include <QString>
#include <QUrl>
#include <QVariantList>
#include <qqmlintegration.h>

class Client;

// subdl.com, and jimaku.cc for Japanese, each with a key of the user's
namespace SubDl {

struct Result {
    QString source = QStringLiteral("SubDL");
    QString fileId;
    QString name;
    QString releaseName;
    QString language;
    QString author;
    QUrl    url;
    int     season = 0;
    int     episode = 0;
    qint64  size = 0;
    bool    hearingImpaired = false;
    // source, author and release split by tabs; the next episode looks for this first
    QString origin() const;
    // identifies the files that came with it under the same language
    QString upload() const;
};

struct Hints {
    QString show;
    QString tmdb;
    QString episodeTitle;
    int     season = 0;
    int     episode = 0;
    // the code of the language the show is spoken in, empty when nobody knows
    QString spoken;
};

struct Query {
    QString title;
    int     season  = 0;
    int     episode = 0;
};
Query parseQuery(QString text);
bool isShow(const Query &asked, const Hints &hints);
// show and season from a file name's part before the episode, empty if none
Query ofFile(QString name, int episode);

QList<Result> forEpisode(QList<Result> results, int season, int episode, const QString &episodeTitle = {});

QList<Result> search(Client *client, const Query &query,
                     const QString &apiKey, const QString &languages, const Hints &hints = {}, int pages = 3);
QList<Result> searchJimaku(Client *client, const Query &query, const QString &apiKey, const Hints &hints = {});
// the app's code for one of SubDL's
QString languageOf(const QString &code);
bool asked(const QString &codes, const QString &language);

QString fetch(Client *client, const Result &result);

QString cachePath(const QString &fileId);

QVariantList languages();

}

struct FindRequest {
    SubDl::Hints hints;
    QString      language;
    // the Result::origin the last episode's had
    QString      release;
    QString      subdlKey, jimakuKey;
    QList<Cue>   reference;
    bool possible() const;
};

struct FoundSubtitle {
    QString path, title, release;
    // the one asked for, or the other Chinese script
    QString lang;
    CueFit  fit;
    // why nothing could be asked, empty when it just is not there
    QString problem;
};

FoundSubtitle findSubtitle(Client &client, const FindRequest &request);

class MpvPlayer;

class SubtitleSearch : public QAbstractListModel
{
    Q_OBJECT
    QML_ANONYMOUS
    Q_PROPERTY(bool    isLoading READ isLoading NOTIFY isLoadingChanged)
    Q_PROPERTY(int     count     READ count     NOTIFY countChanged)
    Q_PROPERTY(QString query     READ query     NOTIFY queryChanged)
    Q_PROPERTY(QString error     READ error     NOTIFY errorChanged)
    Q_PROPERTY(QVariantList languages READ languages CONSTANT)
public:
    enum { DisplayNameRole = Qt::UserRole, ReleaseRole, LanguageRole, AuthorRole,
           EpisodeRole, HiRole, TagsRole, SlotRole, FetchingRole, SourceRole };

    explicit SubtitleSearch(QObject *parent = nullptr);
    ~SubtitleSearch();

    Q_INVOKABLE void search(const QString &query, const QVariantMap &hints = {});
    Q_INVOKABLE void searchIfNew(const QString &query, const QVariantMap &hints = {});
    // as Subtitles::pick
    Q_INVOKABLE void use(int row, int slot = 0);

    int  count() const { return m_rows.size(); }
    bool isLoading() const { return m_searchWatcher.isRunning(); }
    QString query() const { return m_query; }
    QString error() const { return m_error; }
    QVariantList languages() const { return SubDl::languages(); }

    int rowCount(const QModelIndex &parent = QModelIndex()) const override;
    QVariant data(const QModelIndex &index, int role = Qt::DisplayRole) const override;
    QHash<int, QByteArray> roleNames() const override;

    Q_SIGNAL void isLoadingChanged();
    Q_SIGNAL void countChanged();
    Q_SIGNAL void queryChanged();
    Q_SIGNAL void errorChanged();

private:
    struct Row {
        SubDl::Result result;
        QString       displayName;
        QStringList   tags;
        QString       localPath;
        int           slot = 0;
        bool          fetching = false;
        // the line it was last asked for
        int           asked = 0;
    };

    struct Outcome {
        QList<SubDl::Result> results;
        QString              error;
    };

    void setResults(const QList<SubDl::Result> &results);
    void setError(const QString &error);
    int  slotFor(const QString &localPath);
    void refreshSlots();
    int  rowForFileId(const QString &fileId) const;
    MpvPlayer *mpv();
    void fetch(int row);
    void open(const Row &row);
    void leaveOut(int row, const QString &language, bool tryNext);

    CancelToken                          m_searchCancel;
    CancelToken                          m_fetchCancel;
    QList<Row>                           m_rows;
    QString                              m_query;
    QString                              m_languages;
    // the query, languages and keys behind the rows
    QString                              m_searched, m_searching;
    QString                              m_error;
    QFutureWatcher<Outcome>              m_searchWatcher;
    QFutureWatcher<void>                 m_fetchWatcher;
    // a pick made while another fetch runs, and the episode it is for
    QString                              m_queuedFileId, m_queuedFor;
    bool                                 m_mpvConnected = false;
};
