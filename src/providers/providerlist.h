#pragma once
#include <QAbstractListModel>
#include <QStringList>
#include <QUrl>
#include <QVariantMap>
#include "app/async.h"
#include <qqmlintegration.h>

class Provider;

class ProviderList : public QAbstractListModel
{
    Q_OBJECT
    QML_ANONYMOUS
    Q_PROPERTY(int      currentIndex     READ currentIndex     WRITE setCurrentIndex     NOTIFY currentIndexChanged)
    Q_PROPERTY(int      currentTypeIndex READ currentTypeIndex WRITE setCurrentTypeIndex NOTIFY currentTypeIndexChanged)
    Q_PROPERTY(QVariant showTypes        READ showTypes                                  NOTIFY namesChanged)
    Q_PROPERTY(QVariantList languageGroups READ languageGroups NOTIFY selectionChanged)
    Q_PROPERTY(QVariantList ordered READ ordered NOTIFY selectionChanged)
    Q_PROPERTY(int allCheckState READ allCheckState NOTIFY selectionChanged)
    Q_PROPERTY(QVariantList filterGroups READ filterGroups NOTIFY filterGroupsChanged)
    Q_PROPERTY(bool filterGroupsReady READ filterGroupsReady NOTIFY filterGroupsChanged)
    Q_PROPERTY(QVariantList sorts READ sorts NOTIFY namesChanged)
    // the types and orders of every site that is on, by name
    Q_PROPERTY(QStringList allTypes READ allTypes NOTIFY selectionChanged)
    Q_PROPERTY(QStringList allSorts READ allSorts NOTIFY selectionChanged)
    // the site and type's sort, kept until the app closes
    Q_PROPERTY(QString sort READ sort NOTIFY sortChanged)
    Q_PROPERTY(QString currentName READ currentName NOTIFY currentIndexChanged)
    Q_PROPERTY(bool filtersSearch READ filtersSearch NOTIFY currentTypeIndexChanged)
    Q_PROPERTY(QVariantList accounts READ accounts CONSTANT)
public:
    explicit ProviderList(QObject *parent = nullptr);
    ~ProviderList() override {
        m_testCancel.cancel();
        m_testRuns.waitAll("Provider test");
    }

    // takes the saved order, as after a copy was read back
    // as the settings have them now
    void takeOrder();
    void takeServers();
    void setProviders(QList<Provider *> &&providers);

    Q_INVOKABLE void cycle(int step = 1);
    Q_INVOKABLE int indexOf(const QString &name) const;
    Q_INVOKABLE bool has(const QString &name) const { return byName(name) != nullptr; }
    // empty for a site without one or unknown to the app
    Q_INVOKABLE QUrl logo(const QString &name) const;
    Q_INVOKABLE QString home(const QString &name) const;
    Q_INVOKABLE void setProviderEnabled(const QString &name, bool enabled);

    Q_INVOKABLE QVariantMap health(const QString &name) const;
    Q_INVOKABLE void testProvider(const QString &name);
    // of the user's relay in China; "" before the first test and without one
    Q_PROPERTY(QString relayStanding MEMBER m_relayStanding NOTIFY relayTested)
    Q_INVOKABLE void testRelay();
    Q_SIGNAL void relayTested();
    Q_SIGNAL void providerTested(QString name, bool ok, int results, int elapsedMs, QString error);
    bool checkSites(bool quiet);
    Q_SIGNAL void sitesChecked(QStringList failed);
    Q_SIGNAL void healthChanged();
    Q_INVOKABLE void setLanguageEnabled(const QString &language, bool enabled);
    Q_INVOKABLE void moveProvider(int from, int to);
    QVariantList ordered() const;
    Q_INVOKABLE void setAllEnabled(bool enabled);
    QVariantList languageGroups() const;
    int allCheckState() const;

    QVariantList accounts() const;
    Provider *currentProvider() const { return m_current; }
    int currentTypeIndex() const { return m_typeIndex; }
    QVariantList filterGroups() const { return m_filterGroups; }
    bool filterGroupsReady() const { return m_filterGroupsReady; }
    QVariantList sorts() const;
    QStringList allTypes() const;
    QStringList allSorts() const;
    QString sort() const;
    void setSort(const QString &sort);
    QString currentName() const;
    bool filtersSearch() const;
    void retryFilterOptions();

    static Provider *byName(const QString &providerName) {
        return s_byName.value(providerName, nullptr);
    }
    static Provider *forUrl(const QUrl &url, QString &showLink, int &episodeIndex);
    static Provider *ownerOfHost(const QUrl &url);

signals:
    void currentIndexChanged();
    void currentTypeIndexChanged();
    void namesChanged();
    void selectionChanged();
    void filterGroupsChanged();
    void sortChanged();

private:
    int  currentIndex() const { return m_index; }
    void setCurrentIndex(int index);
    void setCurrentTypeIndex(int index);
    QVariant showTypes() const {
        return QVariant::fromValue(m_types.isEmpty() ? QStringList{"All"} : m_types);
    }

    static QString registrableTail(const QString &host);
    static QString languageLabel(const QString &language);
    void refreshFilterGroups();
    void askFilterGroups();
    QString filterKey() const;

    enum { NameRole = Qt::UserRole, LanguageRole };
    // true when it turned one back on, since Browse needs one
    bool rebuildEnabledProviders();
    void rebuildSaying();
    bool providerEnabled(const QString &name) const;
    int rowCount(const QModelIndex &parent = QModelIndex()) const override;
    QVariant data(const QModelIndex &index, int role = Qt::DisplayRole) const override;
    QHash<int, QByteArray> roleNames() const override;

    QList<Provider *> m_providers;
    QList<Provider *> m_allProviders;
    inline static QHash<QString, Provider *> s_byName;
    Provider *m_current = nullptr;
    CancelToken m_testCancel;
    RunSet m_testRuns;
    QString m_relayStanding;
    bool m_checking = false;
    int m_index = -1;
    int m_typeIndex = 0;
    QStringList m_types;
    QVariantList m_filterGroups;
    bool m_filterGroupsReady = false;
    QHash<QString, QVariantList> m_filterCache;
    QFuture<void> m_filterRun;
    QHash<QString, QString> m_sorts;
    // a language switch starts a new one, so options read in the old language are dropped
    int m_filterLanguage = 0;
};
