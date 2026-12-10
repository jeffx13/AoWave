#include "ui/searchresults.h"
#include "providers/provider.h"
#include "app/logger.h"
#include <QtConcurrent/QtConcurrentRun>
#include <QDateTime>
#include <QRegularExpression>
#include <algorithm>
#include <cmath>
#include "app/exception.h"

SearchResults::SearchResults(QObject *parent)
    : QAbstractListModel(parent)
{
    connect(&m_watcher, &QFutureWatcher<Page>::finished,
            this, &SearchResults::onSearchFinished);
    connect(&m_watcher, &QFutureWatcher<Page>::finished,
            this, &SearchResults::isLoadingChanged);
}

int SearchResults::rowCount(const QModelIndex &parent) const {
    return parent.isValid() ? 0 : m_list.count();
}

QVariant SearchResults::data(const QModelIndex &index, int role) const {
    if (!index.isValid() || index.row() >= m_list.size()) return {};
    const ShowData &show = m_list.at(index.row());
    switch (role) {
    case TitleRole:     return show.title;
    case CoverRole:     return show.coverUrl;
    case LinkRole:      return show.link;
    case LatestTxtRole: return show.latestTxt;
    case SubtitleRole:  return show.subtitle;
    case ViewsRole:     return viewsText(show.viewCount, show.provider ? show.provider->language() : QString());
    case UploadedRole:  return uploadedText(show.uploadedAt, QDateTime::currentSecsSinceEpoch(),
                                            show.provider ? show.provider->language() : QString());
    case UploaderRole:  return show.uploaderId;
    case ScoreRole:     return show.score;
    case FigureRole:    return show.figure;
    default:            return {};
    }
}

QHash<int, QByteArray> SearchResults::roleNames() const {
    return {
        {TitleRole,     "title"},
        {CoverRole,     "cover"},
        {LinkRole,      "link"},
        {LatestTxtRole, "latestTxt"},
        {SubtitleRole,  "subtitle"},
        {ViewsRole,     "views"},
        {UploadedRole,  "uploaded"},
        {UploaderRole,  "uploaderId"},
        {ScoreRole,     "score"},
        {FigureRole,    "figure"},
    };
}

QString SearchResults::viewsText(qint64 views, const QString &language) {
    return Provider::countText(views, language);
}

qint64 SearchResults::parseCount(const QString &text) {
    static const QRegularExpression count(QStringLiteral(R"(^\s*(\d+(?:\.\d+)?)\s*(k|m|b|w|千|万|萬|亿|億)?\s*\+?\s*$)"),
                                          QRegularExpression::CaseInsensitiveOption);
    const auto m = count.match(QString(text).remove(QLatin1Char(',')));
    if (!m.hasMatch()) return -1;
    static const QHash<QString, double> units{{"k", 1e3}, {"千", 1e3}, {"m", 1e6}, {"b", 1e9}, {"w", 1e4},
                                              {"万", 1e4}, {"萬", 1e4}, {"亿", 1e8}, {"億", 1e8}};
    const double value = m.captured(1).toDouble() * units.value(m.captured(2).toLower(), 1.0);
    return value < 9e15 ? qint64(std::llround(value)) : -1;
}

bool LocalFilter::keeps(const ShowData &show) const {
    if (minViews > 0 && show.viewCount >= 0 && show.viewCount < minViews) return false;
    if (show.uploadedAt > 0 && ((from > 0 && show.uploadedAt < from) || (to > 0 && show.uploadedAt > to))) return false;
    return show.duration <= 0 || (show.duration >= minSeconds && (maxSeconds <= 0 || show.duration < maxSeconds));
}

QString SearchResults::uploadedText(qint64 uploadedAt, qint64 now, const QString &language) {
    return Provider::agoText(uploadedAt, now, language);
}

void SearchResults::onSearchFinished() {
    m_running = false;
    if (m_cancel.isCancelled() || !m_watcher.future().isValid()) return;

    Page page;
    try {
        page = m_watcher.result();
    } catch (const AppException &ex) {
        failed(ex.message(), ex.cure() == AppException::SignIn);
        return;
    } catch (const std::exception &ex) {
        failed(QString::fromUtf8(ex.what()));
        return;
    } catch (...) {
        failed(tr("Unknown error."));
        return;
    }
    if (!page.error.isEmpty()) {
        failed(page.error);
        return;
    }
    m_hasMore = m_rawMore = page.more && m_rawMore;
    m_nextSitePage = m_rawNext = page.next;
    m_filterPaused = page.more && page.shows.isEmpty() && page.hidden > 0;
    m_failure.clear();
    m_moreFailure.clear();
    // an empty first page still replaces the last list and the pages a filter change re-reads
    if (!m_landed && m_currentPage == 1) {
        m_raw.clear();
        m_rawMore = false;
        setResults({}, true);
    }
    emit moreChanged();
}

void SearchResults::land(QList<ShowData> all, QList<ShowData> kept, int next) {
    const bool fresh = m_currentPage == 1 && !m_landed;
    if (fresh) {
        m_raw.clear();
        m_hidden = 0;
    }
    m_hidden += int(all.size() - kept.size());
    // a site repeating its last page would be asked for ever; reading ahead repeats two at most
    bool repeated = !fresh && !all.isEmpty();
    if (repeated) {
        QSet<QString> known;
        for (const ShowData &show : std::as_const(m_raw)) known.insert(show.link);
        repeated = std::all_of(all.cbegin(), all.cend(), [&known](const ShowData &show) { return known.contains(show.link); });
    }
    m_raw.append(std::move(all));
    m_rawNext = m_nextSitePage = next;
    // more may follow until the run ends, even after a failure or cancel
    m_repeats = repeated ? m_repeats + 1 : 0;
    m_rawMore = m_repeats < 3;
    m_landed = true;
    setResults(std::move(kept), fresh);
    emit moreChanged();
    if (fresh) emit isLoadingChanged();
}

void SearchResults::setResults(QList<ShowData> results, bool fresh) {
    // a feed listed by release names a show again on a later page, also within the pages one fetch read
    QSet<QString> shown;
    if (!fresh)
        for (const ShowData &show : std::as_const(m_list)) shown.insert(show.link);
    results.removeIf([&](const ShowData &show) {
        if (shown.contains(show.link)) return true;
        shown.insert(show.link);
        return false;
    });
    if (!fresh) {
        if (results.isEmpty()) return;
        const int first = int(m_list.count());
        beginInsertRows(QModelIndex(), first, first + int(results.count()) - 1);
        m_list.append(std::move(results));
        endInsertRows();
    } else {
        m_ran = true;
        m_cancelled = false;
        beginResetModel();
        m_list = std::move(results);
        endResetModel();
    }
    emit countChanged(int(m_list.count()));
}

void SearchResults::failed(const QString &message, bool wantsSignIn) {
    if (m_currentPage > 1 || m_landed) {
        logWarn() << "Library" << QStringLiteral("search:") << "page" << m_nextSitePage << "failed:" << message;
        m_moreFailure = message;
        if (m_currentPage > 1 && !m_landed) --m_currentPage;
        m_hasMore = true;
        emit moreChanged();
        return;
    }
    m_hasMore = false;
    logWarn() << "Library" << QStringLiteral("search:") << "failed:" << message;
    m_failure = message;
    m_wantsSignIn = wantsSignIn;
    m_raw.clear();
    m_rawKey.clear();
    setResults({}, true);
}

void SearchResults::startPage(int page) {
    if (!m_moreFailure.isEmpty()) {
        m_moreFailure.clear();
        emit moreChanged();
    }
    m_cancel.cancel();
    m_cancel = CancelToken{};
    m_currentPage = page;
    m_landed = false;
    if (m_cancelled) {
        m_cancelled = false;
        emit countChanged(int(m_list.count()));
    }
    if (page == 1) {
        m_nextSitePage = 1;
        m_hidden = 0;
    }
    m_filterPaused = false;
    m_rawMore = true;
    m_running = true;
    // also when a first page takes over from a later page's loading row
    emit isLoadingChanged();
    const Landed landed = [this, cancel = m_cancel](QList<ShowData> all, QList<ShowData> kept, int next) {
        QMetaObject::invokeMethod(this, [this, cancel, all = std::move(all), kept = std::move(kept), next]() mutable {
            if (!cancel.isCancelled()) land(std::move(all), std::move(kept), next);
        }, Qt::QueuedConnection);
    };
    m_watcher.setFuture(m_runs.add(QtConcurrent::run([search = m_lastSearch, site = m_nextSitePage, cancel = m_cancel, landed]() {
        Client client(cancel);
        Page result = search(&client, site, landed);
        if (result.shows.isEmpty() || !result.more) result.error = client.lastError();
        return result;
    })));
}

// changed local filters re-filter the pages read, fetching on only below a page's worth
void SearchResults::runSearch(const QString &key, const LocalFilter &local, SearchFunc &&func) {
    m_lastSearch = std::move(func);
    if (key != m_rawKey || m_raw.isEmpty() || m_running) {
        m_rawKey = key;
        startPage(1);
        return;
    }
    QList<ShowData> kept = m_raw;
    if (local.active()) kept.removeIf([&local](const ShowData &show) { return !local.keeps(show); });
    m_currentPage = 1;
    m_hidden = int(m_raw.size() - kept.size());
    m_hasMore = m_rawMore;
    m_nextSitePage = m_rawNext;
    m_filterPaused = false;
    m_failure.clear();
    m_moreFailure.clear();
    const qsizetype shown = kept.size();
    setResults(std::move(kept), true);
    emit moreChanged();
    if (shown < 20) fetchMore();
}

// the app's own filters fetch on, up to 10 of the site's pages, until a page's worth is left
SearchResults::Page SearchResults::fetchPages(const std::function<QList<ShowData>(int)> &fetch,
                                              const LocalFilter &local, int at, const Landed &landed) {
    Page page;
    for (int fetched = 0; fetched < (local.active() ? 10 : 1); ++fetched) {
        QList<ShowData> all = fetch(at++);
        for (ShowData &show : all) show.tidy();
        page.more = !all.isEmpty();
        if (!page.more) break;
        QList<ShowData> kept = all;
        if (local.active()) kept.removeIf([&local](const ShowData &show) { return !local.keeps(show); });
        page.hidden += int(all.size() - kept.size());
        page.shows.append(kept);
        const qsizetype size = all.size();
        if (landed) landed(std::move(all), std::move(kept), at);
        if (page.shows.size() >= size) break;
    }
    page.next = at;
    return page;
}

static QString requestKey(const BrowseRequest &request, const Provider *provider) {
    QStringList parts{provider->name(), QString::number(request.typeIndex), request.sort, request.query};
    for (auto it = request.filters.cbegin(); it != request.filters.cend(); ++it)
        parts << it.key() + QLatin1Char('=') + it.value().toString();
    return parts.join(QLatin1Char('|'));
}

void SearchResults::putAside() {
    const bool fetching = m_running && !m_landed;
    m_aside.append({m_site, m_rawKey, m_failure, m_moreFailure, m_list, m_raw, m_lastSearch,
                    fetching && m_currentPage > 1 ? m_currentPage - 1 : m_currentPage, m_nextSitePage, m_rawNext, m_hidden, m_repeats,
                    m_hasMore || m_running, m_rawMore, m_filterPaused, !(fetching && m_currentPage == 1), m_cancelled, m_wantsSignIn});
}

void SearchResults::takeBack() {
    if (m_aside.isEmpty()) return;
    Aside back = m_aside.takeLast();
    m_cancel.cancel();
    const bool wasRunning = std::exchange(m_running, false);
    m_rawKey = back.rawKey;
    m_failure = back.failure;
    m_wantsSignIn = back.wantsSignIn;
    m_moreFailure = back.moreFailure;
    m_raw = std::move(back.raw);
    m_lastSearch = std::move(back.search);
    m_currentPage = back.page;
    m_nextSitePage = back.nextSitePage;
    m_rawNext = back.rawNext;
    m_hidden = back.hidden;
    m_repeats = back.repeats;
    m_hasMore = back.hasMore;
    m_rawMore = back.rawMore;
    m_filterPaused = back.filterPaused;
    m_landed = true;
    setSite(back.site);
    setResults(std::move(back.list), true);
    if (std::exchange(m_cancelled, back.cancelled) != back.cancelled) emit countChanged(int(m_list.count()));
    emit moreChanged();
    if (wasRunning) emit isLoadingChanged();
    if (!back.came) reload();
}

void SearchResults::search(const QString &query, Provider *provider, const LocalFilter &local) {
    setSite(provider->name());
    runSearch(requestKey({query, -1, {}, {}}, provider), local, [query, provider, local](Client *client, int at, const Landed &landed) {
        client->setProvider(provider->name());
        return fetchPages([&](int sitePage) { return provider->search(client, query, sitePage); }, local, at, landed);
    });
}

void SearchResults::browse(const BrowseRequest &request, Provider *provider, const LocalFilter &local) {
    setSite(provider->name());
    runSearch(requestKey(request, provider), local, [request, provider, local](Client *client, int at, const Landed &landed) {
        client->setProvider(provider->name());
        return fetchPages([&](int sitePage) { return provider->browse(client, request, sitePage); }, local, at, landed);
    });
}

void SearchResults::cancel() {
    // a second Escape while the worker winds down would step the page back twice
    if (!m_running || m_cancel.isCancelled()) return;
    logWarn() << "Library" << QStringLiteral("search:") << "Cancelling operation";
    m_cancel.cancel();
    if (m_currentPage == 1 && !m_landed) {
        m_hasMore = false;
        m_raw.clear();
        m_rawKey.clear();
        m_failure.clear();
        setResults({}, true);
    } else {
        if (m_currentPage > 1 && !m_landed) --m_currentPage;
        m_moreFailure = tr("Cancelled");
        m_hasMore = true;
    }
    m_cancelled = true;
    emit countChanged(int(m_list.count()));
    emit moreChanged();
}

void SearchResults::fetchMore() {
    if (!canFetchMore()) return;
    m_hasMore = false;
    startPage(m_currentPage + 1);
}

void SearchResults::retryMore() {
    if ((m_moreFailure.isEmpty() && !m_filterPaused) || m_running) return;
    // before fetchMore(), whose canFetchMore() would refuse
    m_moreFailure.clear();
    m_filterPaused = false;
    fetchMore();
}

void SearchResults::reload() {
    if (!m_lastSearch) return;
    m_raw.clear();
    startPage(1);
}
