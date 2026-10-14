#include "ui/searchresults.h"
#include "providers/provider.h"
#include "app/logger.h"
#include <QtConcurrent/QtConcurrentRun>
#include <QDateTime>
#include "app/exception.h"

SearchResults::SearchResults(QObject *parent)
    : QAbstractListModel(parent)
{
    connect(&m_watcher, &QFutureWatcher<Page>::finished,
            this, &SearchResults::onSearchFinished);
    connect(&m_watcher, &QFutureWatcher<Page>::started,
            this, &SearchResults::isLoadingChanged);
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
    case CoverAspectRole: return show.coverAspect;
    case SubtitleRole:  return show.subtitle;
    case ViewsRole:     return viewsText(show.viewCount);
    case UploadedRole:  return uploadedText(show.uploadedAt, QDateTime::currentSecsSinceEpoch());
    case UploaderRole:  return show.uploaderId;
    default:            return {};
    }
}

QHash<int, QByteArray> SearchResults::roleNames() const {
    return {
        {TitleRole,     "title"},
        {CoverRole,     "cover"},
        {LinkRole,      "link"},
        {LatestTxtRole, "latestTxt"},
        {CoverAspectRole, "coverAspect"},
        {SubtitleRole,  "subtitle"},
        {ViewsRole,     "views"},
        {UploadedRole,  "uploaded"},
        {UploaderRole,  "uploaderId"},
    };
}

QString SearchResults::viewsText(qint64 views) {
    if (views < 10000) return views < 0 ? QString() : QString::number(views);
    qint64 tenths = (views + 500) / 1000;  // tenths of 万, rounded half up
    if (tenths < 100000) return QStringLiteral("%1.%2万").arg(tenths / 10).arg(tenths % 10);
    tenths = (views + 5000000) / 10000000;
    return QStringLiteral("%1.%2亿").arg(tenths / 10).arg(tenths % 10);
}

QString SearchResults::uploadedText(qint64 uploadedAt, qint64 now) {
    if (uploadedAt <= 0) return {};
    const qint64 age = qMax<qint64>(0, now - uploadedAt);
    if (age < 60) return QStringLiteral("刚刚");
    if (age < 3600) return QStringLiteral("%1分钟前").arg(age / 60);
    if (age < 86400) return QStringLiteral("%1小时前").arg(age / 3600);
    if (age < 7 * 86400) return QStringLiteral("%1天前").arg(age / 86400);
    return QDateTime::fromSecsSinceEpoch(uploadedAt).toString(QStringLiteral("dd/MM/yy"));
}

void SearchResults::onSearchFinished() {
    if (m_cancel.isCancelled() || !m_watcher.future().isValid()) return;

    Page page;
    try {
        page = m_watcher.result();
    } catch (const AppException &ex) {
        failed(ex.message());
        return;
    } catch (const std::exception &ex) {
        failed(QString::fromUtf8(ex.what()));
        return;
    } catch (...) {
        failed(tr("Unknown error."));
        return;
    }
    if (page.shows.isEmpty() && !page.error.isEmpty()) {
        failed(page.error);
        return;
    }
    m_hasMore = !page.shows.isEmpty();
    m_failure.clear();
    m_moreFailure.clear();
    setResults(std::move(page.shows));
    emit moreChanged();
}

void SearchResults::setResults(QList<ShowData> results) {
    if (m_currentPage > 1) {
        // a feed listed by release names a show again on a later page
        QSet<QString> shown;
        for (const ShowData &show : std::as_const(m_list)) shown.insert(show.link);
        results.removeIf([&](const ShowData &show) {
            if (shown.contains(show.link)) return true;
            shown.insert(show.link);
            return false;
        });
        if (results.isEmpty()) return;
        const int first = int(m_list.count());
        beginInsertRows(QModelIndex(), first, first + int(results.count()) - 1);
        m_list.append(std::move(results));
        endInsertRows();
    } else {
        m_ran = true;
        beginResetModel();
        m_list = std::move(results);
        endResetModel();
    }
    emit countChanged(int(m_list.count()));
}

void SearchResults::failed(const QString &message) {
    if (m_currentPage > 1) {
        logWarn() << "Library" << QStringLiteral("search:") << "page" << m_currentPage << "failed:" << message;
        m_moreFailure = message;
        --m_currentPage;
        m_hasMore = true;
        emit moreChanged();
        return;
    }
    m_hasMore = false;
    logWarn() << "Library" << QStringLiteral("search:") << "failed:" << message;
    m_failure = message;
    setResults({});
}

void SearchResults::startPage(int page) {
    if (!m_moreFailure.isEmpty()) {
        m_moreFailure.clear();
        emit moreChanged();
    }
    m_cancel.cancel();
    m_cancel = CancelToken{};
    m_currentPage = page;
    m_watcher.setFuture(m_runs.add(QtConcurrent::run([search = m_lastSearch, page, cancel = m_cancel]() {
        Client client(cancel);
        Page result{search(&client, page), {}};
        if (result.shows.isEmpty()) result.error = client.lastError();
        return result;
    })));
}

void SearchResults::runSearch(int page, SearchFunc &&func) {
    m_lastSearch = std::move(func);
    startPage(page);
}

void SearchResults::search(const QString &query, int page, int type, Provider *provider) {
    runSearch(page, [query, type, provider](Client *client, int at) {
        client->setProvider(provider->name());
        return provider->search(client, query, at, type);
    });
}

void SearchResults::latest(int page, int type, Provider *provider) {
    runSearch(page, [type, provider](Client *client, int at) {
        client->setProvider(provider->name());
        return provider->latest(client, at, type);
    });
}

void SearchResults::popular(int page, int type, Provider *provider) {
    runSearch(page, [type, provider](Client *client, int at) {
        client->setProvider(provider->name());
        return provider->popular(client, at, type);
    });
}

void SearchResults::filtered(const QString &query, int page, int type, Provider *provider,
                             const QVariantMap &filters, bool latest) {
    runSearch(page, [query, type, provider, filters, latest](Client *client, int at) {
        client->setProvider(provider->name());
        FilterBrowse *browse = provider->filters();
        return browse ? browse->filtered(client, query, at, type, filters, latest) : QList<ShowData>();
    });
}

void SearchResults::cancel() {
    // a second Escape while the worker winds down would step the page back twice
    if (m_watcher.isRunning() && !m_cancel.isCancelled()) {
        logWarn() << "Library" << QStringLiteral("search:") << "Cancelling operation";
        m_cancel.cancel();
        if (m_currentPage > 1) {
            --m_currentPage;
            m_hasMore = true;
            emit moreChanged();
        }
    }
}

void SearchResults::fetchMore() {
    if (!canFetchMore()) return;
    m_hasMore = false;
    startPage(m_currentPage + 1);
}

void SearchResults::retryMore() {
    if (m_moreFailure.isEmpty() || m_watcher.isRunning()) return;
    m_moreFailure.clear();   // before fetchMore(), whose canFetchMore() would refuse
    fetchMore();
}

void SearchResults::reload() {
    if (m_lastSearch) startPage(1);
}
