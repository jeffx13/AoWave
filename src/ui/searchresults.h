#pragma once
#include <QAbstractListModel>
#include <QFutureWatcher>
#include "app/async.h"
#include "net/client.h"
#include "providers/showdata.h"
#include <qqmlintegration.h>

struct BrowseRequest;

// filtering the app does itself on a site's pages, where the site cannot
struct LocalFilter {
    qint64 minViews = 0;
    qint64 from = 0, to = 0;  // upload times in seconds since the epoch, 0 for an open end
    int minSeconds = 0, maxSeconds = 0;
    bool active() const { return minViews > 0 || from > 0 || to > 0 || minSeconds > 0 || maxSeconds > 0; }
    // a show the site gives no figure for stays
    bool keeps(const ShowData &show) const;
};

class SearchResults : public QAbstractListModel
{
    Q_OBJECT
    QML_ANONYMOUS
    Q_PROPERTY(bool isLoading READ isLoading NOTIFY isLoadingChanged)
    Q_PROPERTY(bool isLoadingMore READ isLoadingMore NOTIFY isLoadingChanged)
    Q_PROPERTY(int  count     READ count     NOTIFY countChanged)
    Q_PROPERTY(bool ran       READ ran       NOTIFY countChanged)
    Q_PROPERTY(QString failure READ failure  NOTIFY countChanged)
    // the failure goes away once the user signs in to the site
    Q_PROPERTY(bool wantsSignIn READ wantsSignIn NOTIFY countChanged)
    Q_PROPERTY(QString moreFailure READ moreFailure NOTIFY moreChanged)
    Q_PROPERTY(bool hasMore   READ hasMore   NOTIFY moreChanged)
    Q_PROPERTY(QString site READ site NOTIFY siteChanged)
    Q_PROPERTY(double listAspect READ listAspect NOTIFY countChanged)
    Q_PROPERTY(int  hidden    READ hidden    NOTIFY moreChanged)
    // the app's own filters left nothing of the last pages fetched, so more waits for retryMore()
    Q_PROPERTY(bool filterPaused READ filterPaused NOTIFY moreChanged)
    // the last fetch was cancelled; reload() or retryMore() takes it up again
    Q_PROPERTY(bool cancelled READ cancelled NOTIFY countChanged)
public:
    enum { TitleRole = Qt::UserRole, CoverRole, LinkRole, LatestTxtRole, SubtitleRole,
           ViewsRole, UploadedRole, UploaderRole, ScoreRole, FigureRole };

    explicit SearchResults(QObject *parent = nullptr);
    ~SearchResults() {
        m_cancel.cancel();
        m_runs.waitAll("SearchResults search");
    }

    void search(const QString &query, Provider *provider, const LocalFilter &local = {});
    void browse(const BrowseRequest &request, Provider *provider, const LocalFilter &local = {});

    bool isLoading() const { return m_running; }
    bool isLoadingMore() const { return m_running && (m_currentPage > 1 || m_landed); }
    bool ran() const { return m_ran; }
    QString site() const { return m_site; }
    QString failure() const { return m_failure; }
    bool wantsSignIn() const { return m_wantsSignIn && !m_failure.isEmpty(); }
    QString moreFailure() const { return m_moreFailure; }
    bool hasMore() const { return m_hasMore; }
    int hidden() const { return m_hidden; }
    bool filterPaused() const { return m_filterPaused; }
    bool cancelled() const { return m_cancelled; }
    double listAspect() const { return m_list.isEmpty() ? 0 : m_list.first().coverAspect; }

    Q_INVOKABLE bool canFetchMore() const {
        return !m_running && m_hasMore && m_moreFailure.isEmpty() && !m_filterPaused;
    }
    Q_INVOKABLE void fetchMore();
    Q_INVOKABLE void retryMore();
    Q_INVOKABLE void reload();
    Q_INVOKABLE void cancel();
    // the list on screen is kept while a search or an uploader's videos take its place
    Q_INVOKABLE void putAside();
    Q_INVOKABLE void takeBack();
    Q_INVOKABLE void dropAside(int keep = 0) { m_aside.resize(qMin<qsizetype>(keep, m_aside.size())); }

    ShowData resultAt(int index) const { return m_list.value(index); }
    Q_INVOKABLE QString linkAt(int index) const { return m_list.value(index).link; }
    int count() const { return m_list.count(); }

    int rowCount(const QModelIndex &parent = QModelIndex()) const override;
    QVariant data(const QModelIndex &index, int role = Qt::DisplayRole) const override;
    QHash<int, QByteArray> roleNames() const override;

    Q_INVOKABLE static QString viewsText(qint64 views, const QString &language = QStringLiteral("zh_CN"));
    Q_INVOKABLE static QString uploadedText(qint64 uploadedAt, qint64 now, const QString &language = QStringLiteral("zh_CN"));
    // a count typed as 1.5万, 300k, 2m, 1亿 or digits, else -1
    Q_INVOKABLE static qint64 parseCount(const QString &text);

    Q_SIGNAL void countChanged(int count);
    Q_SIGNAL void isLoadingChanged();
    Q_SIGNAL void moreChanged();
    Q_SIGNAL void siteChanged();

private:
    struct Page {
        QList<ShowData> shows;
        QString error;
        int hidden = 0;  // left out by the app's own filters
        int next = 0;    // the site's page to fetch next
        bool more = false;
    };
    using Landed = std::function<void(QList<ShowData> all, QList<ShowData> kept, int next)>;
    using SearchFunc = std::function<Page(Client *client, int sitePage, const Landed &landed)>;
    void runSearch(const QString &key, const LocalFilter &local, SearchFunc &&func);
    void setSite(const QString &site) { if (std::exchange(m_site, site) != site) emit siteChanged(); }
    static Page fetchPages(const std::function<QList<ShowData>(int sitePage)> &fetch, const LocalFilter &local, int at,
                           const Landed &landed);
    void startPage(int page);
    void land(QList<ShowData> all, QList<ShowData> kept, int next);
    void onSearchFinished();
    void failed(const QString &message, bool wantsSignIn = false);
    void setResults(QList<ShowData> results, bool fresh);

    struct Aside {
        QString site, rawKey, failure, moreFailure;
        QList<ShowData> list, raw;
        SearchFunc search;
        int page = 1, nextSitePage = 1, rawNext = 1, hidden = 0, repeats = 0;
        bool hasMore = false, rawMore = false, filterPaused = false;
        bool came = false;  // else it was still on its way, and is asked for again
        bool cancelled = false, wantsSignIn = false;
    };
    QList<Aside> m_aside;
    QString m_site;

    CancelToken m_cancel;
    QFutureWatcher<Page> m_watcher;
    RunSet m_runs;
    QList<ShowData> m_list;
    SearchFunc m_lastSearch;
    bool m_hasMore = false;
    bool m_ran = false;
    QString m_failure;
    bool m_wantsSignIn = false;
    QString m_moreFailure;
    int m_currentPage = 1;
    int m_nextSitePage = 1;
    int m_hidden = 0;
    bool m_filterPaused = false;
    bool m_cancelled = false;
    // the last request's site pages unfiltered, so filter changes show at once; key omits filters
    QString m_rawKey;
    QList<ShowData> m_raw;
    int m_rawNext = 1;
    bool m_rawMore = false;
    int m_repeats = 0;
    bool m_landed = false;  // the run fetching now has shown a page
    // until the run's end reaches this thread, after its last page
    bool m_running = false;
};
