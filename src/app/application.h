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
#include "library/keepsakes.h"
#include "library/library.h"
#include "library/mangayomisync.h"
#include "library/storeddata.h"
#include "media/playlist/playlist.h"
#include "media/player/skiptimes.h"
#include "providers/providerlist.h"
#include "library/trackers/trackerlinks.h"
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

class QQuickItem;
class QQuickItemGrabResult;

class Application : public QObject
{
    Q_OBJECT
    Q_PROPERTY(ProviderList      *providers      READ providers      CONSTANT)
    Q_PROPERTY(TrackerList       *trackers       READ trackers       CONSTANT)
    Q_PROPERTY(TrackerLinks      *links          READ links          CONSTANT)
    Q_PROPERTY(CurrentShow       *show           READ show           CONSTANT)
    Q_PROPERTY(SearchResults     *results        READ results        CONSTANT)
    Q_PROPERTY(SearchResults     *migrateSearch  READ migrateSearch  CONSTANT)
    Q_PROPERTY(Library           *library        READ library        CONSTANT)
    Q_PROPERTY(StoredData        *stored         READ stored         CONSTANT)
    Q_PROPERTY(Keepsakes         *keepsakes      READ keepsakes      CONSTANT)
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
    // the cover (Boss key) shows, so nothing outside the window names what is watched
    Q_PROPERTY(bool covered MEMBER m_covered NOTIFY coveredChanged)
    Q_PROPERTY(bool screenOn MEMBER m_screenOn NOTIFY screenOnChanged)
    // with a file or a link, so the window opens on the player
    Q_PROPERTY(bool launchedToPlay MEMBER m_launchedToPlay CONSTANT)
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

public:
    static bool isNewerVersion(const QString &latest, const QString &current);
    void attachWindow(QWindow *window);
    Q_SIGNAL void coveredChanged();
    Q_SIGNAL void screenOnChanged();
    // what the program was started with is open, or could not be opened
    Q_SIGNAL void launchOpened();
    static bool quiet() { return Platform::quiet(); }
    Q_SLOT void keepIn(const QUrl &url) const;
    static QString version() { return QStringLiteral(APP_VERSION); }
    void openArgument(const QString &argument);
    explicit Application(const QString &launchPath);
    ~Application();
    // saves and sends what is left, for a process that then ends at once
    void finish();
    // a watched download goes to the Recycle Bin only once the player let go of it
    bool playerHoldsDownload() const { return !m_watchedFiles.isEmpty(); }
    Application(const Application &) = delete;
    Application &operator=(const Application &) = delete;

    Q_INVOKABLE void search(const QString &query, const QVariantMap &filters = {});
    // sort is one of the site's orders, "" for the one last picked there
    Q_INVOKABLE void browse(const QString &sort, const QVariantMap &filters = {});
    Q_INVOKABLE void loadShow(int index, bool fromLibrary);
    Q_INVOKABLE void reloadShow();
    Q_INVOKABLE void playFromEpisodeList(int index, bool append);
    Q_INVOKABLE void continueWatching(bool fromStart = false);
    // rows hold the show's row before a move, empty after an add; an empty map when nothing changed
    Q_INVOKABLE QVariantMap addToLibrary(int index, int libraryType);
    // these two for a show known by its card alone, as in History or on another's page
    Q_INVOKABLE QVariantMap addCardToLibrary(const QString &link, const QString &providerName, const QString &title,
                                             const QString &cover, int libraryType);
    Q_INVOKABLE void queueCard(const QString &link, const QString &providerName, const QString &title, const QString &cover,
                               bool play = false);
    Q_INVOKABLE void appendToPlaylists(int index, bool fromLibrary, bool play = false);
    Q_INVOKABLE void resumeFromHistory(const QString &link, bool fromStart = false);
    // the Queue and Download of a History row; fromStart as Resume would have it
    Q_INVOKABLE void queueFromHistory(const QString &link);
    Q_INVOKABLE void downloadResume(const QString &link, bool fromStart);
    // a list that is not open is asked from its site first
    Q_INVOKABLE void markWatched(const QStringList &links);
    Q_INVOKABLE void downloadUnwatched(const QStringList &links);
    // an invalid index means the episode that plays
    Q_INVOKABLE void toggleWatched(const QModelIndex &index = {});
    // of a file on the Downloads page
    Q_INVOKABLE void markDownload(const QString &path, bool watched);
    Q_INVOKABLE void undoWatched(const QVariantList &before);
    // before goes to undoWatched(), or to keepWatched() once the Undo has passed
    Q_SIGNAL void pickedWatched(int episodes, const QVariantList &before, bool watched);
    Q_INVOKABLE void keepWatched(const QVariantList &before);
    // maxHeight -1 is the Maximum quality setting
    Q_INVOKABLE void downloadCurrentShow(int startIndex, int endIndex = -1, int maxHeight = -1);
    Q_INVOKABLE void downloadEpisodes(const QList<int> &rows, int maxHeight = -1);
    Q_INVOKABLE QString episodeUrl(int index) const;
    // empty if nothing to push; read as the mark is made, since its Undo can outlast the list
    Q_INVOKABLE QVariantMap markedEpisode(const QString &showLink);
    Q_INVOKABLE void pushMarked(const QString &showLink, const QVariantMap &marked);
    Q_INVOKABLE int episodeDownloadState(int index) const;
    // of an episode in the player's list; the state is -1 where nothing can be downloaded
    Q_INVOKABLE int rowDownloadState(const QModelIndex &index) const;
    Q_INVOKABLE void downloadRow(const QModelIndex &index);
    // downloaded and queued counts of these rows, and queued of the whole show
    Q_INVOKABLE QVariantMap downloadCounts(const QList<int> &rows) const;
    // by row, {state, progress} with DownloadTask's states, for the shown show's episodes under way
    Q_INVOKABLE QVariantMap downloadsUnderWay() const;
    Q_INVOKABLE void copyToClipboard(const QString &text, bool notify = true);
    // saves a grabToImage result beside the screenshots; its file, or empty after telling why not
    Q_INVOKABLE QString savePicture(QQuickItemGrabResult *shot, const QString &name) const;
    Q_INVOKABLE void copyPicture(QQuickItemGrabResult *shot) const;
    // 32 units large, x and y its tip; an empty picture restores the usual pointer
    Q_INVOKABLE void setPointer(QQuickItem *item, const QUrl &picture, double x, double y) const;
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
    Q_INVOKABLE QString siteUrl(const QString &link, const QString &providerName) const;
    Q_INVOKABLE void focusPreviousWindow(QWindow *window) {
        if (window) Platform::focusPreviousWindow(window->winId());
    }
    Q_INVOKABLE void showWindow();
    Q_INVOKABLE void restoreWithoutFocus(QWindow *window) {
        if (window) Platform::restoreWithoutFocus(window->winId());
    }
    // true where nothing but the item itself takes a press or shows words
    Q_INVOKABLE bool emptyAt(QQuickItem *item, double x, double y) const;
    // Screen.desktopAvailable* in QML spans every monitor
    Q_INVOKABLE QRect availableRect(QWindow *window) const {
        QScreen *screen = window && window->screen() ? window->screen() : QGuiApplication::primaryScreen();
        return screen ? screen->availableGeometry() : QRect();
    }
    // of the monitor there, or nothing where none is
    Q_INVOKABLE QRect availableAt(const QPoint &point) const {
        const QScreen *screen = QGuiApplication::screenAt(point);
        return screen ? screen->availableGeometry() : QRect();
    }

    Q_INVOKABLE void searchOnProvider(const QString &providerName, const QString &query);
    Q_INVOKABLE void migrateShow(const QString &oldLink, int resultIndex, int resumeEpisode);
    Q_INVOKABLE void openShowInfo(const QString &link, const QString &providerName, const QString &title,
                                  const QString &cover = {});

    bool openWith() const { return Platform::openWithRegistered(); }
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
    void refreshYtdlpVersion();
    Q_INVOKABLE void updateYtdlp();
    QString jsRuntime() const { return m_jsRuntime; }
    bool jsRuntimeBusy() const { return m_jsRuntimeBusy; }
    Q_INVOKABLE void findJsRuntime() { applyJsRuntime(QStringLiteral("find")); }
    Q_INVOKABLE void useJsRuntime(const QUrl &file);
    Q_SIGNAL void jsRuntimeChanged();
    Q_SIGNAL void ytdlpStatusChanged();

    QString toolVersions() const;
    Q_INVOKABLE void readToolVersions();
    Q_SIGNAL void toolVersionsChanged();

    void setFont();

private:
    void pushWatched(const QString &showLink, int number, const QString &episodeLink);
    TrackerLinks::Show trackedShow(const QString &link) const;
    bool isUnmarked(const QString &link, int through) const;
    QString titleOf(const QString &link) const;
    QVariantMap told(const PlaylistItem &list, int row) const;
    QVariantMap placeEpisode(const PlaylistItem &list) const;
    QVariantMap markRows(const QSharedPointer<PlaylistItem> &list, int first, int last, bool watched);
    QVariantMap markCounted(const Playlist::Counted &counted, const QSharedPointer<PlaylistItem> &list, bool watched, bool ofShow);
    QString downloadToResume(const QString &link, bool fromStart) const;
    void checkForUpdates(bool manual);
    void afterFirstFrame();
    void announceNewEpisodes(const QVariantList &shows);
    void updateJumpList();
    void runYtdlp(const QStringList &arguments, std::function<void(bool ok, const QString &output)> done);
    void applyJsRuntime(const QString &how);
    QPointer<QWindow> m_window;
    bool m_launchedToPlay = false;
    QString m_launchPath;
    void openLaunched();
    bool m_covered = false;
    bool m_screenOn = true;
    QList<Platform::JumpItem> m_jumpList;

    ProviderList      *providers()      { return &m_providers; }
    TrackerList       *trackers()       { return &m_trackers; }
    TrackerLinks      *links()          { return &m_links; }
    CurrentShow       *show()           { return &m_show; }
    SearchResults     *results()        { return &m_results; }
    SearchResults     *migrateSearch()  { return &m_migrateSearch; }
    Library           *library()        { return &m_library; }
    StoredData        *stored()         { return &m_stored; }
    Keepsakes         *keepsakes()      { return &m_keepsakes; }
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
    void append(const ShowData &show, bool play);
    QVariantMap addShow(const ShowData &show, int libraryType);
    ShowData cardShow(const QString &link, const QString &providerName, const QString &title, const QString &cover) const;
    void openEntry(const LibraryEntry &entry, bool autoResume, bool fromStart = false);
    ShowData::WatchState watchOf(const QString &link) const;
    ShowData::WatchState relink(const QString &asked, const QString &link);
    void reopenShow(bool navigate);
    void reportMissingProvider(const QString &provider, const QString &title);

    // destroyed last, outliving models whose workers are in flight
    ProviderList        m_providers{this};
    TrackerList         m_trackers{this};

    SearchResults       m_results;
    SearchResults       m_migrateSearch;
    bool                m_resumeFromStart = false;
    QString             m_checkedLink;
    int                 m_checkedCount = 0;
    bool                m_afterFirstFrameDone = false;

    // before the playlist, which writes to it until its workers stop
    Library             m_library;
    StoredData          m_stored{m_library};
    Keepsakes           m_keepsakes{m_library};
    TrackerLinks        m_links{m_library, m_trackers};
    QStringList         m_signedIn;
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

    // watched downloads on their way to the Recycle Bin, and those whose mark can still be undone
    QSet<QString>       m_watchedFiles, m_undoableFiles;
    void dropWatched(const QString &path, int tries = 6);

    void withLists(const QStringList &links, const std::function<void(const QList<ShowData> &)> &then, bool quiet = false);
    RunSet              m_listRuns;
    QFuture<void>       m_migrateFuture;
    CancelToken         m_closing;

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
};

DECLARE_QML_NAMED_SINGLETON(Application, App)
