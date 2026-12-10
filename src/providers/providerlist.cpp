#include "providers/providerlist.h"
#include "providers/provider.h"
#include "app/settings.h"
#include "app/mainwindow.h"
#include "app/exception.h"
#include "app/logger.h"
#include "net/client.h"
#include "net/cloudflare.h"
#include <QDateTime>
#include <QElapsedTimer>
#include <QtConcurrent/QtConcurrentRun>
#include <QLocale>

QVariantList ProviderList::accounts() const {
    QVariantList accounts;
    for (Provider *provider : m_allProviders)
        if (Account *account = provider->account()) accounts.append(QVariant::fromValue(account));
    return accounts;
}

void ProviderList::setProviders(QList<Provider *> &&providers) {
    m_allProviders = std::move(providers);
    s_byName.clear();
    for (Provider *provider : std::as_const(m_allProviders)) {
        provider->setParent(this);
        s_byName.insert(provider->name(), provider);
    }
    takeServers();
    takeOrder();
}

void ProviderList::takeServers() {
    const QMap<QString, QString> picks = Settings::instance().section(Config::ServerPicks);
    for (Provider *provider : std::as_const(m_allProviders)) provider->setPreferredServer(picks.value(provider->name()));
}

void ProviderList::takeOrder() {
    const QStringList saved = Settings::instance().get(Config::ProviderOrder);
    std::stable_sort(m_allProviders.begin(), m_allProviders.end(), [&saved](Provider *a, Provider *b) {
        const auto rank = [&saved](Provider *p) {
            const qsizetype at = saved.indexOf(p->name());
            return at < 0 ? saved.size() : at;
        };
        return rank(a) < rank(b);
    });
    rebuildEnabledProviders();
}

void ProviderList::moveProvider(int from, int to) {
    if (from == to || from < 0 || to < 0 || from >= m_allProviders.size() || to >= m_allProviders.size()) return;
    m_allProviders.move(from, to);
    QStringList order;
    for (Provider *provider : std::as_const(m_allProviders)) order << provider->name();
    Settings::instance().set(Config::ProviderOrder, order);
    rebuildEnabledProviders();
}

Provider *ProviderList::forUrl(const QUrl &url, QString &showLink, int &episodeIndex) {
    for (Provider *provider : std::as_const(s_byName))
        if (provider->parseUrl(url, showLink, episodeIndex)) return provider;
    return nullptr;
}

Provider *ProviderList::ownerOfHost(const QUrl &url) {
    const QString host = url.host().toLower();
    if (host.isEmpty()) return nullptr;

    Provider *best = nullptr;
    int bestLength = 0;
    for (Provider *provider : std::as_const(s_byName)) {
        const QString providerHost = QUrl(provider->hostUrl()).host().toLower();
        if (providerHost.isEmpty()) continue;
        const QString tail = registrableTail(providerHost);
        if (tail.isEmpty()) continue;
        if (host != tail && !host.endsWith(QLatin1Char('.') + tail)) continue;
        if (tail.size() > bestLength) { best = provider; bestLength = tail.size(); }
    }
    return best;
}

QString ProviderList::registrableTail(const QString &host) {
    const QStringList labels = host.split(QLatin1Char('.'), Qt::SkipEmptyParts);
    if (labels.size() < 2) return host;
    return labels.mid(labels.size() - 2).join(QLatin1Char('.'));
}

ProviderList::ProviderList(QObject *parent) : QAbstractListModel(parent) {
    connect(this, &ProviderList::currentTypeIndexChanged, this, &ProviderList::refreshFilterGroups);
    connect(this, &ProviderList::currentTypeIndexChanged, this, &ProviderList::sortChanged);
    connect(this, &ProviderList::currentTypeIndexChanged, this, &ProviderList::namesChanged);
    // names and filters come in the app's language, so a switch reads them again
    connect(&Settings::instance(), &Settings::uiLanguageChanged, this, [this] {
        if (m_current) m_types = m_current->availableTypes();
        ++m_filterLanguage;
        m_filterCache.clear();
        emit namesChanged();
        // emitted again, as a renamed list sends the type box to its top; filters reload too
        emit currentTypeIndexChanged();
        emit selectionChanged();
    });
}

void ProviderList::setCurrentIndex(int index) {
    if (index == m_index || index < 0 || index >= m_providers.size()) return;

    const QString previousType = (m_typeIndex >= 0 && m_typeIndex < m_types.size())
                                     ? m_types.at(m_typeIndex) : QString();

    m_index = index;
    m_current = m_providers.at(index);
    m_types = m_current->availableTypes();
    const int carried = previousType.isEmpty() ? -1 : m_types.indexOf(previousType);
    m_typeIndex = qMax(carried, 0);
    emit currentIndexChanged();
    // the list before the place in it, since a combo box handed a new list starts at its top
    emit namesChanged();
    emit currentTypeIndexChanged();
}

void ProviderList::setCurrentTypeIndex(int index) {
    if (index == m_typeIndex || index < 0 || index >= m_types.size()) return;
    m_typeIndex = index;
    emit currentTypeIndexChanged();
}

bool ProviderList::filtersSearch() const {
    return m_current && m_current->filtersSearch(m_typeIndex);
}

QVariantList ProviderList::sorts() const {
    return m_current ? m_current->sorts(m_typeIndex) : QVariantList();
}

QStringList ProviderList::allTypes() const {
    QStringList names;
    for (const Provider *provider : m_providers) names += provider->availableTypes();
    names.removeDuplicates();
    return names;
}

QStringList ProviderList::allSorts() const {
    QStringList names;
    for (const Provider *provider : m_providers)
        for (int type = 0; type < provider->availableTypes().size(); ++type)
            for (const QVariant &sort : provider->sorts(type)) names << sort.toMap().value(QStringLiteral("label")).toString();
    names.removeDuplicates();
    return names;
}

QString ProviderList::currentName() const {
    return m_current ? m_current->name() : QString();
}

QString ProviderList::sort() const {
    const QVariantList all = sorts();
    if (all.isEmpty()) return {};
    const QString picked = m_sorts.value(filterKey());
    const bool offered = std::any_of(all.cbegin(), all.cend(), [&picked](const QVariant &option) {
        return option.toMap().value(QStringLiteral("value")).toString() == picked;
    });
    return offered ? picked : all.first().toMap().value(QStringLiteral("value")).toString();
}

void ProviderList::setSort(const QString &sort) {
    const QVariantList all = sorts();
    const bool offered = std::any_of(all.cbegin(), all.cend(), [&sort](const QVariant &option) {
        return option.toMap().value(QStringLiteral("value")).toString() == sort;
    });
    if (!offered || sort == this->sort()) return;
    m_sorts.insert(filterKey(), sort);
    emit sortChanged();
}

// by the type's place, since its name follows the app's language
QString ProviderList::filterKey() const {
    return m_current ? m_current->name() + QLatin1Char('/') + QString::number(m_typeIndex) : QString();
}

void ProviderList::refreshFilterGroups() {
    const QString key = filterKey();
    m_filterGroups = m_filterCache.value(key);
    m_filterGroupsReady = key.isEmpty() || m_filterCache.contains(key);
    emit filterGroupsChanged();
    if (!m_filterGroupsReady) askFilterGroups();
}

void ProviderList::askFilterGroups() {
    m_filterRun = m_testRuns.add(QtConcurrent::run([this, provider = m_current, type = m_typeIndex, key = filterKey(),
                                                    cancel = m_testCancel, language = m_filterLanguage]() {
        Client client(cancel, false);
        QVariantList options;
        bool failed = false;
        try {
            options = provider->filterGroups(&client, type);
            // a list that failed to come would be a chip with nothing in it
            options.removeIf([](const QVariant &group) { return group.toMap().value(QStringLiteral("options")).toList().isEmpty(); });
        } catch (const std::exception &e) {
            failed = true;
            logWarn() << "Sources" << provider->name() << "filter options:" << e.what();
        } catch (...) {
            failed = true;
            logWarn() << "Sources" << provider->name() << "filter options: unknown error";
        }
        // a group a request failed for comes back on the next browse
        failed = failed || !client.lastError().isEmpty();
        if (cancel.isCancelled()) return;
        QMetaObject::invokeMethod(this, [this, key, options, failed, language]() {
            if (language != m_filterLanguage) return;
            if (!failed) m_filterCache.insert(key, options);
            if (key != filterKey()) return;
            // the same options again keep the chip row as it is
            if (m_filterGroupsReady && options == m_filterGroups) return;
            m_filterGroups = options;
            m_filterGroupsReady = true;
            emit filterGroupsChanged();
        }, Qt::QueuedConnection);
    }));
}

// the chips that came stay meanwhile: the browse that asks reads them at once
void ProviderList::retryFilterOptions() {
    const QString key = filterKey();
    if (m_filterGroupsReady && !key.isEmpty() && !m_filterCache.contains(key) && !m_filterRun.isRunning()) askFilterGroups();
}

QUrl ProviderList::logo(const QString &name) const {
    const Provider *site = byName(name);
    return site ? site->logo() : QUrl();
}

QString ProviderList::home(const QString &name) const {
    const Provider *site = byName(name);
    return site ? site->hostUrl() : QString();
}

int ProviderList::indexOf(const QString &name) const {
    for (int i = 0; i < m_providers.size(); ++i)
        if (m_providers.at(i)->name() == name) return i;
    return -1;
}

void ProviderList::cycle(int step) {
    if (m_providers.isEmpty()) return;
    const int count = int(m_providers.size());
    setCurrentIndex(((m_index + step) % count + count) % count);
}

int ProviderList::rowCount(const QModelIndex &parent) const {
    return parent.isValid() ? 0 : m_providers.size();
}

QVariant ProviderList::data(const QModelIndex &index, int role) const {
    if (index.row() < 0 || index.row() >= m_providers.size())
        return {};
    if (role == NameRole) return m_providers.at(index.row())->name();
    if (role == LanguageRole) return m_providers.at(index.row())->language();
    return {};
}

QHash<int, QByteArray> ProviderList::roleNames() const {
    return {{NameRole, "text"}, {LanguageRole, "language"}};
}

bool ProviderList::providerEnabled(const QString &name) const {
    return Settings::instance().value(QStringLiteral("providers/enabled/") + name, true).toBool();
}

bool ProviderList::rebuildEnabledProviders() {
    Provider *previous = m_current;
    bool keptOne = false;
    beginResetModel();
    m_providers.clear();
    for (Provider *provider : std::as_const(m_allProviders))
        if (providerEnabled(provider->name())) m_providers.append(provider);
    // Browse needs a provider, so turning off the last one keeps the current or the first on
    if (m_providers.isEmpty() && !m_allProviders.isEmpty()) {
        Provider *kept = m_allProviders.contains(previous) ? previous : m_allProviders.first();
        Settings::instance().setValue(QStringLiteral("providers/enabled/") + kept->name(), true);
        m_providers.append(kept);
        keptOne = true;
    }
    if (const int kept = int(m_providers.indexOf(previous)); kept >= 0) {
        m_index = kept;
        endResetModel();
        emit currentIndexChanged();
        emit selectionChanged();
        return keptOne;
    }
    m_index = -1;
    m_current = nullptr;
    m_types.clear();
    m_typeIndex = 0;
    endResetModel();
    if (!m_providers.isEmpty()) setCurrentIndex(0);
    else { emit currentIndexChanged(); emit currentTypeIndexChanged(); }
    emit selectionChanged();
    return keptOne;
}

void ProviderList::setProviderEnabled(const QString &name, bool enabled) {
    if (!s_byName.contains(name) || providerEnabled(name) == enabled) return;
    Settings::instance().setValue(QStringLiteral("providers/enabled/") + name, enabled);
    rebuildSaying();
}

// a switch that turns itself back on says why
void ProviderList::rebuildSaying() {
    if (rebuildEnabledProviders()) MainWindow::instance().reportInfo(tr("At least one provider stays on."));
}

void ProviderList::setLanguageEnabled(const QString &language, bool enabled) {
    for (Provider *provider : std::as_const(m_allProviders))
        if (provider->language() == language)
            Settings::instance().setValue(QStringLiteral("providers/enabled/") + provider->name(), enabled);
    rebuildSaying();
}

void ProviderList::setAllEnabled(bool enabled) {
    for (Provider *provider : std::as_const(m_allProviders))
        Settings::instance().setValue(QStringLiteral("providers/enabled/") + provider->name(), enabled);
    rebuildSaying();
}

int ProviderList::allCheckState() const {
    return m_providers.isEmpty() ? Qt::Unchecked
        : m_providers.size() == m_allProviders.size() ? Qt::Checked : Qt::PartiallyChecked;
}

QVariantMap ProviderList::health(const QString &name) const {
    Provider *provider = byName(name);
    return provider ? ProviderHealth::statsFor(provider->name()) : QVariantMap{};
}

namespace {

struct Probe {
    int count = 0;
    int elapsedMs = 0;
    int status = 0;
    QString error;
    bool ok() const { return error.isEmpty() && count > 0; }
};

Probe probe(Provider *provider, Client &client) {
    Probe result;
    QElapsedTimer clock;
    clock.start();
    // a Chinese site can find nothing for a Latin letter (OleVod), which would read as down
    const QString query = provider->language().startsWith(QLatin1String("zh")) ? QStringLiteral("的") : QStringLiteral("a");
    try {
        result.count = int(provider->search(&client, query, 1).size());
    } catch (const std::exception &e) {
        result.error = QString::fromUtf8(e.what());
    } catch (...) {
        result.error = QStringLiteral("unknown error");
    }
    result.elapsedMs = int(clock.elapsed());
    result.status = client.lastStatus();
    // a site that swallowed its network error would read as "no results"
    if (result.error.isEmpty() && result.count == 0) result.error = client.lastError();
    return result;
}

}

void ProviderList::testProvider(const QString &name) {
    Provider *provider = byName(name);
    if (!provider) return;
    ProviderHealth::reset(provider->name());
    emit healthChanged();

    m_testRuns.add(QtConcurrent::run([this, provider, name, cancel = m_testCancel]() {
        Client client(cancel, false);
        client.setProvider(provider->name());
        const Probe result = probe(provider, client);
        if (cancel.isCancelled()) return;
        QMetaObject::invokeMethod(this, [this, name, result]() {
            emit providerTested(name, result.ok(), result.count, result.elapsedMs, result.error);
            emit healthChanged();
        }, Qt::QueuedConnection);
    }));
}

void ProviderList::testRelay() {
    m_relayStanding = Client::relay().isEmpty() ? QString() : tr("Testing…");
    emit relayTested();
    if (m_relayStanding.isEmpty()) return;
    m_testRuns.add(QtConcurrent::run([this, address = Client::relay(), cancel = m_testCancel]() {
        const QString standing = Client(cancel, false).relayStanding();
        if (cancel.isCancelled()) return;
        QMetaObject::invokeMethod(this, [this, address, standing]() {
            if (address != Client::relay()) return;
            m_relayStanding = standing;
            emit relayTested();
        }, Qt::QueuedConnection);
    }));
}

bool ProviderList::checkSites(bool quiet) {
    constexpr qint64 kWeekSeconds = 7 * 24 * 3600;
    const qint64 now = QDateTime::currentSecsSinceEpoch();
    const qint64 last = Settings::instance().get(Config::ProvidersChecked);
    if (quiet || m_checking || (last > 0 && last <= now && now - last < kWeekSeconds)) return false;

    QList<Provider *> asked;
    for (Provider *provider : std::as_const(m_providers)) {
        if (Cloudflare::behindCloudflare(QUrl(provider->hostUrl()).host()))
            logInfo() << "Sources" << provider->name() + QLatin1Char(':') << "not in the weekly check, the Cloudflare check fronts the site";
        else
            asked.append(provider);
    }
    if (asked.isEmpty()) return false;

    m_checking = true;
    m_testRuns.add(QtConcurrent::run([this, asked, cancel = m_testCancel]() {
        QStringList failed;
        int skipped = 0;
        for (Provider *provider : asked) {
            if (cancel.isCancelled()) return;
            Client client(cancel, false);
            client.setBypassEnabled(false).setProvider(provider->name());
            const Probe result = probe(provider, client);
            if (cancel.isCancelled()) return;
            if (result.ok()) {
                logInfo() << "Sources" << provider->name() + QLatin1Char(':') << "weekly check:" << result.count
                        << "results in" << result.elapsedMs << "ms";
            } else if (!result.error.isEmpty() && (result.status == 403 || result.status == 503)) {
                logInfo() << "Sources" << provider->name() + QLatin1Char(':') << "weekly check skipped:" << result.error;
                ++skipped;
            } else {
                logWarn() << "Sources" << provider->name() + QLatin1Char(':') << "weekly check failed:"
                          << (result.error.isEmpty() ? QStringLiteral("no results") : result.error);
                failed << provider->name();
            }
        }
        const bool answered = asked.size() - skipped - failed.size() > 0;
        QMetaObject::invokeMethod(this, [this, failed, answered]() {
            m_checking = false;
            if (!answered) return;
            Settings::instance().set(Config::ProvidersChecked, QDateTime::currentSecsSinceEpoch());
            emit sitesChecked(failed);
        }, Qt::QueuedConnection);
    }));
    return true;
}

QString ProviderList::languageLabel(const QString &language) {
    static const QHash<QString, QString> labels{
        {"en", QStringLiteral("English")}, {"zh_CN", QStringLiteral("简体中文")}, {"zh_TW", QStringLiteral("繁體中文")},
        {"ja", QStringLiteral("日本語")}, {"ko", QStringLiteral("한국어")},
    };
    return labels.value(language, QLocale(language).nativeLanguageName());
}

QVariantList ProviderList::ordered() const {
    QVariantList result;
    for (Provider *provider : m_allProviders)
        result.append(QVariantMap{{"name", provider->name()}, {"language", languageLabel(provider->language())},
                                  {"types", provider->availableTypes()},
                                  {"enabled", providerEnabled(provider->name())}, {"account", QVariant::fromValue(provider->account())}});
    return result;
}

QVariantList ProviderList::languageGroups() const {
    QMap<QString, QVariantList> groups;
    for (Provider *provider : m_allProviders)
        groups[provider->language()].append(QVariantMap{{"name", provider->name()},
                                                       {"enabled", providerEnabled(provider->name())}});
    QVariantList result;
    for (auto it = groups.cbegin(); it != groups.cend(); ++it) {
        int enabled = 0;
        for (const auto &entry : it.value()) enabled += entry.toMap().value("enabled").toBool();
        const QString label = languageLabel(it.key());
        result.append(QVariantMap{{"language", it.key()}, {"label", label}, {"providers", it.value()},
            {"checkState", enabled == 0 ? Qt::Unchecked : enabled == it.value().size() ? Qt::Checked : Qt::PartiallyChecked}});
    }
    return result;
}
