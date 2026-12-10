#pragma once

#include <QObject>
#include <QGuiApplication>
#include <QClipboard>
#include <QFile>
#include <QFuture>
#include <QJsonDocument>
#include <QJsonObject>
#include <QPointer>
#include <QTranslator>
#include <QScreen>
#include <QWindow>
#include "system/platform.h"
#include "ui/shortcuts.h"

#include "app/logger.h"
#include "app/qmlsingleton.h"
#include "system/discordpresence.h"
#include "app/settings.h"
#include "library/downloads/downloadqueue.h"
#include "library/library.h"
#include "library/mangayomisync.h"
#include "media/playlist/playlist.h"
#include "media/player/skiptimes.h"
#include "providers/providerlist.h"
#include "library/trackers/tracker.h"
#include "ui/searchresults.h"
#include "ui/currentshow.h"
#include "media/player/subtitlesearch.h"

// the app's own catalogues, resources/translations/<language>.json
class UiTranslator final : public QTranslator {
public:
    using QTranslator::QTranslator;

    bool setLanguage(const QString &language) {
        m_messages = {};
        if (language == QLatin1String("en")) return true;
        QFile file(QStringLiteral(":/" MAIN_MODULE_URI "/resources/translations/%1.json").arg(language));
        if (!file.open(QIODevice::ReadOnly)) return false;
        const QJsonDocument catalog = QJsonDocument::fromJson(file.readAll());
        if (!catalog.isObject()) return false;
        m_messages = catalog.object();
        return true;
    }

    QString translate(const char *, const char *sourceText, const char *, int n) const override {
        QString translated = m_messages.value(QString::fromUtf8(sourceText)).toString();
        if (n >= 0) translated.replace(QStringLiteral("%n"), QString::number(n));
        return translated;
    }

    bool isEmpty() const override { return m_messages.isEmpty(); }

private:
    QJsonObject m_messages;
};

class Application : public QObject
{
    Q_OBJECT
    Q_PROPERTY(ProviderList      *providers      READ providers      CONSTANT)
    Q_PROPERTY(TrackerList       *trackers       READ trackers       CONSTANT)
    Q_PROPERTY(CurrentShow       *show           READ show           CONSTANT)
    Q_PROPERTY(SearchResults     *explorer       READ explorer       CONSTANT)
    Q_PROPERTY(SearchResults     *migrateSearch  READ migrateSearch  CONSTANT)
    Q_PROPERTY(Library           *library        READ library        CONSTANT)
    Q_PROPERTY(MangayomiSync     *mangayomi      READ mangayomi      CONSTANT)
    Q_PROPERTY(LibraryProxyModel *libraryModel   READ libraryModel   CONSTANT)
    Q_PROPERTY(Playlist          *playlist       READ playlist       CONSTANT)
    Q_PROPERTY(SkipTimes         *skipTimes      READ skipTimes      CONSTANT)
    Q_PROPERTY(SubtitleSearch    *subtitleSearch READ subtitleSearch CONSTANT)
    Q_PROPERTY(DownloadQueue     *downloads      READ downloads      CONSTANT)
    Q_PROPERTY(LogListModel      *logList        READ logList        CONSTANT)
    Q_PROPERTY(LogFilterModel    *logView        READ logView        CONSTANT)
    Q_PROPERTY(Settings          *settings       READ settings       CONSTANT)
    Q_PROPERTY(Shortcuts         *shortcuts      READ shortcuts      CONSTANT)
    Q_PROPERTY(bool quiet READ quiet CONSTANT)
    Q_PROPERTY(bool simplifiesChinese READ simplifiesChinese CONSTANT)
    Q_PROPERTY(QString version READ version CONSTANT)
    Q_PROPERTY(bool openWith READ openWith WRITE setOpenWith NOTIFY openWithChanged)
    Q_PROPERTY(QString updateVersion READ updateVersion NOTIFY updateChanged)
    Q_PROPERTY(QString updateUrl READ updateUrl NOTIFY updateChanged)
    Q_PROPERTY(bool updateChecking READ updateChecking NOTIFY updateCheckingChanged)
    Q_PROPERTY(QString ytdlpStatus READ ytdlpStatus NOTIFY ytdlpStatusChanged)
    Q_PROPERTY(bool ytdlpBusy READ ytdlpBusy NOTIFY ytdlpStatusChanged)
    Q_PROPERTY(QString jsRuntime READ jsRuntime NOTIFY jsRuntimeChanged)
    Q_PROPERTY(bool jsRuntimeBusy READ jsRuntimeBusy NOTIFY jsRuntimeChanged)
    Q_PROPERTY(QString toolVersions READ toolVersions NOTIFY toolVersionsChanged)
    Q_PROPERTY(double cacheBytes READ cacheBytes NOTIFY cacheBytesChanged)

public:
    static bool isNewerVersion(const QString &latest, const QString &current);
    void attachWindow(QWindow *window);
    static bool quiet() { return Platform::quiet(); }
    static QString version() { return QStringLiteral(APP_VERSION); }
    void openArgument(const QString &argument);
    explicit Application(const QString &launchPath);
    ~Application();
    Application(const Application &) = delete;
    Application &operator=(const Application &) = delete;

    Q_INVOKABLE void search(const QString &query, const QVariantMap &filters = {});
    // Explore's list in one of the site's orders ("" for the one last picked there), narrowed by filters
    Q_INVOKABLE void browse(const QString &sort, const QVariantMap &filters = {});
    Q_INVOKABLE void loadShow(int index, bool fromLibrary);
    Q_INVOKABLE void reloadShow();
    Q_INVOKABLE void playFromEpisodeList(int index, bool append);
    Q_INVOKABLE void continueWatching(bool fromStart = false);
    // rows hold the show's row before a move, empty after an add; an empty map when nothing changed
    Q_INVOKABLE QVariantMap addToLibrary(int index, int libraryType);
    Q_INVOKABLE void appendToPlaylists(int index, bool fromLibrary, bool play = false);
    Q_INVOKABLE void resumeFromHistory(const QString &link, bool fromStart = false);
    // maxHeight -1 is the Maximum quality setting
    Q_INVOKABLE void downloadCurrentShow(int startIndex, int endIndex = -1, int maxHeight = -1);
    Q_INVOKABLE void downloadEpisodes(const QList<int> &rows, int maxHeight = -1);
    Q_INVOKABLE QString episodeUrl(int index) const;
    Q_INVOKABLE void markPlaylistEpisode(const QModelIndex &index, bool watched);
    // the episode a mark pushes, the place's once it counts as watched, else -1; read as the mark is
    // made, since its Undo can outlast the show's list
    Q_INVOKABLE int markedEpisode(const QString &showLink);
    Q_INVOKABLE void pushMarked(const QString &showLink, int episode);
    Q_INVOKABLE int episodeDownloadState(int index) const;
    // downloaded and queued counts of these rows, and queued of the whole show
    Q_INVOKABLE QVariantMap downloadCounts(const QList<int> &rows) const;
    Q_INVOKABLE void copyToClipboard(const QString &text, bool notify = true);
    // a few lines that say which build, system and picture a copied log came from
    Q_INVOKABLE QString diagnostics() const;
    Q_INVOKABLE double coveredFraction(QWindow *window) const {
        return window ? Platform::coveredFraction(window->winId()) : 0.0;
    }
    Q_INVOKABLE void setPipWindow(QWindow *window, bool pip) {
        if (!window) return;
        Platform::setTopmost(window->winId(), pip);
        Platform::setRoundedCorners(window->winId(), pip);
    }
    Q_INVOKABLE QString showUrl(int index, bool fromLibrary) const;
    Q_INVOKABLE void focusPreviousWindow(QWindow *window) {
        if (window) Platform::focusPreviousWindow(window->winId());
    }
    Q_INVOKABLE void restoreWithoutFocus(QWindow *window) {
        if (window) Platform::restoreWithoutFocus(window->winId());
    }
    // Screen.desktopAvailable* in QML spans every monitor
    Q_INVOKABLE QRect availableRect(QWindow *window) const {
        QScreen *screen = window && window->screen() ? window->screen() : QGuiApplication::primaryScreen();
        return screen ? screen->availableGeometry() : QRect();
    }

    Q_INVOKABLE void searchOnProvider(const QString &providerName, const QString &query);
    Q_INVOKABLE void migrateShow(const QString &oldLink, int resultIndex, int resumeEpisode);
    Q_INVOKABLE void openShowInfo(const QString &link, const QString &providerName, const QString &title,
                                  const QString &cover = {});

    bool openWith() const { return Platform::openWithRegistered(); }
    bool simplifiesChinese() const;
    void setOpenWith(bool on);
    Q_SIGNAL void openWithChanged();

    QString updateVersion() const { return m_updateVersion; }
    QString updateUrl() const { return m_updateUrl; }
    Q_INVOKABLE void dismissUpdate();
    Q_SIGNAL void updateChanged();
    bool updateChecking() const { return m_updateChecking; }
    Q_INVOKABLE void checkForUpdatesNow() { checkForUpdates(true); }
    Q_SIGNAL void updateCheckingChanged();

    QString ytdlpStatus() const { return m_ytdlpStatus; }
    bool ytdlpBusy() const { return m_ytdlpBusy; }
    Q_INVOKABLE void refreshYtdlpVersion();
    Q_INVOKABLE void updateYtdlp();
    QString jsRuntime() const { return m_jsRuntime; }
    bool jsRuntimeBusy() const { return m_jsRuntimeBusy; }
    Q_INVOKABLE void findJsRuntime() { applyJsRuntime(QStringLiteral("find")); }
    Q_INVOKABLE void useJsRuntime(const QUrl &file);
    Q_SIGNAL void jsRuntimeChanged();
    Q_SIGNAL void ytdlpStatusChanged();

    // one line per program: the bundled tools, mpv once the player exists, and Qt
    QString toolVersions() const;
    Q_INVOKABLE void readToolVersions();
    Q_SIGNAL void toolVersionsChanged();

    // bytes of covers, danmaku and subtitles in data\cache; -1 while measuring
    double cacheBytes() const { return m_cacheBytes; }
    Q_INVOKABLE void measureCache();
    Q_INVOKABLE void clearCache();
    Q_SIGNAL void cacheBytesChanged();
    // what Clear empties under dir; returns the bytes found, or freed when remove is set
    static qint64 sweepCache(const QString &dir, bool remove);

    void setFont(const QString &fontPath);
    // a CJK font sets "·", curly quotes and "/" wide, which spread separators, quoted names and paths
    static QByteArray narrowPunctuation(QByteArray font);

private:
    void pushWatched(const QString &showLink, int episodeNumber);
    void checkForUpdates(bool manual);
    void afterFirstFrame();
    void announceNewEpisodes(const QVariantList &shows);
    void updateJumpList();
    void runYtdlp(const QStringList &arguments, std::function<void(bool ok, const QString &output)> done);
    void applyJsRuntime(const QString &how);
    QPointer<QWindow> m_window;
    QList<Platform::JumpItem> m_jumpList;

    ProviderList      *providers()      { return &m_providers; }
    TrackerList       *trackers()       { return &m_trackers; }
    CurrentShow       *show()           { return &m_show; }
    SearchResults     *explorer()       { return &m_explorer; }
    SearchResults     *migrateSearch()  { return &m_migrateSearch; }
    Library           *library()        { return &m_library; }
    MangayomiSync     *mangayomi()      { return &m_mangayomi; }
    LibraryProxyModel *libraryModel()   { return &m_libraryProxyModel; }
    Playlist          *playlist()       { return &m_playlist; }
    SkipTimes         *skipTimes()      { return &m_skipTimes; }
    SubtitleSearch    *subtitleSearch() { return &m_subtitleSearch; }
    DownloadQueue     *downloads()      { return &m_downloads; }
    LogListModel      *logList()        { return &Log::logListModel; }
    LogFilterModel    *logView()        { return &m_logView; }
    Settings          *settings()       { return &Settings::instance(); }
    Shortcuts         *shortcuts()      { return &m_shortcuts; }

    void loadResult(SearchResults &src, int index);
    void appendResult(SearchResults &src, int index, bool play);
    void openEntry(const LibraryEntry &entry, bool autoResume, bool fromStart = false);
    std::pair<ShowData, ShowData::WatchState> currentShowAgain() const;
    void reopenShow(bool navigate);
    void reportMissingProvider(const QString &provider, const QString &title);

    // destroyed last: outlives models with workers in flight
    ProviderList        m_providers{this};
    TrackerList         m_trackers{this};

    SearchResults       m_explorer;
    SearchResults       m_migrateSearch;
    QString             m_autoResumeLink;
    bool                m_resumeFromStart = false;
    QString             m_checkedLink;
    int                 m_checkedCount = 0;
    bool                m_afterFirstFrameDone = false;

    // before the playlist, which writes to it until its workers stop
    Library             m_library;
    LibraryProxyModel   m_libraryProxyModel;
    // after the library, which it writes to
    MangayomiSync       m_mangayomi{m_library};

    Playlist            m_playlist;

    DownloadQueue       m_downloads;

    CurrentShow         m_show{this};
    SkipTimes           m_skipTimes{this};
    SubtitleSearch      m_subtitleSearch{this};
    DiscordPresence     m_discordPresence{this};
    LogFilterModel      m_logView{this};

    // show to the MyAnimeList entry asked for from AniList's idMal, until it loads
    QHash<QString, QString> m_malFromAniList;

    CancelToken         m_migrateCancel;
    QFuture<void>       m_migrateFuture;

    CancelToken         m_updateCancel;
    Shortcuts           m_shortcuts;
    QString             m_updateVersion;
    QString             m_updateUrl;
    bool                m_updateChecking = false;
    QString             m_ytdlpStatus;
    bool                m_ytdlpBusy = false;
    QString             m_jsRuntime;
    bool                m_jsRuntimeBusy = false;
    QFuture<void>       m_updateFuture;
    QString             m_ytdlpVersion;
    QStringList         m_tools;
    QFuture<void>       m_toolsFuture;
    double              m_cacheBytes = -1;
    QFuture<void>       m_cacheFuture;
};

DECLARE_QML_NAMED_SINGLETON(Application, App)
