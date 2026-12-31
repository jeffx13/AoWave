#include "app/application.h"
#include "app/hans.h"
#include <QDir>
#include "media/playlist/localmedia.h"
#include <QFutureWatcher>
#include "media/playlist/ytdlp.h"
#include "library/trackers/tracker.h"
#include <QFile>
#include <QFontMetricsF>
#include <QQuickStyle>
#include <QtQuick/private/qquickflickable_p.h>
#include <QtQuick/private/qquickitem_p.h>
#include <QtQuickTemplates2/private/qquickoverlay_p_p.h>
#include <QVersionNumber>
#include <QtConcurrent/QtConcurrentMap>
#include <QtConcurrent/QtConcurrentRun>
#include <QThreadPool>
#include <QCursor>
#include <QPixmap>
#include <QQuickItem>
#include <QQuickItemGrabResult>
#include <QQuickWindow>
#include <QAbstractAnimation>
#include <QElapsedTimer>
#include <QStyleHints>
#include <QTimer>
#include <QClipboard>
#include <QDesktopServices>
#include <QGuiApplication>
#include <QFileInfo>
#include <QProcess>
#include <QRegularExpression>
#include <libxml/parser.h>
#include "app/async.h"
#include "app/logger.h"
#include "library/choices.h"
#include "app/settings.h"
#include "app/mainwindow.h"
#include "media/player/danmaku.h"
#include "media/player/mpvplayer.h"
#include "media/render/videooutput.h"
#include <QSysInfo>
#include "net/client.h"
#include "net/hlsproxy.h"
#include "net/cloudflare.h"
#include "system/mediasession.h"
#include "system/platform.h"
#include "providers/sites/allanime.h"
#include "providers/sites/anikoto.h"
#include "providers/sites/animepahe.h"
#include "providers/sites/duboku.h"
#include "providers/sites/olevod.h"
#include "providers/sites/pstream.h"
#include "providers/sites/bilibili.h"
#include "providers/sites/iyf.h"

static const QString kResumeArgument = QStringLiteral("aowave:resume?");

// Qt 6.12 closes one popup per press and clears that mark at the next press, but not a right one
void MainWindow::letPopupsClose(QQuickWindow *window) {
    if (auto *overlay = QQuickOverlay::overlay(window)) QQuickOverlayPrivate::get(overlay)->closeCascadeStopped = false;
}

void MainWindow::setPage(int page) {
    m_page = Page(page);
    // once a page rests, not in the midst of leafing
    QTimer::singleShot(4000, this, [this, turn = ++m_turns] { if (turn == m_turns) Platform::returnFreedMemory(); });
}
void MainWindow::keepTabIn(QQuickItem *item) { QQuickItemPrivate::get(item)->isTabFence = true; }

namespace {
// Flickable starts its glide anew with each step of a wheel and drops the rest of the last one
class ListGlide : public QAbstractAnimation {
public:
    int duration() const override { return -1; }

    // false once the list has nowhere to go, so that what lies under it may turn
    bool turn(QQuickFlickable *list, const QWheelEvent *wheel) {
        if (state() != Running || m_list != list || elsewhere()) {
            stop();
            m_across.rest(list->contentX());
            m_down.rest(list->contentY());
        }
        const QPoint by = wheel->angleDelta();
        // a wheel turns by whole notches of 120
        const bool notches = by.x() % 120 == 0 && by.y() % 120 == 0;
        if (!notches) m_touched.start();
        m_fine = !notches || (m_touched.isValid() && !m_touched.hasExpired(400));
        // a browser goes 100 pixels for the three lines that Windows has a notch for
        const double line = m_fine ? 100 / 3.0 : 24, lines = QGuiApplication::styleHints()->wheelScrollLines();
        const auto direction = list->flickableDirection();
        const auto [left, right] = ends(list, Qt::Horizontal);
        const auto [top, bottom] = ends(list, Qt::Vertical);
        const bool goes = (direction != QQuickFlickable::VerticalFlick && m_across.push(-by.x() / 120.0 * lines * line, left, right))
                        | (direction != QQuickFlickable::HorizontalFlick && m_down.push(-by.y() / 120.0 * lines * line, top, bottom));
        // a list that has just come to its end keeps the rest of the turn from the page behind it
        if (!goes) return m_list == list && (state() == Running || !m_turned.hasExpired(400));
        m_turned.start();
        m_list = list;
        if (state() != Running) {
            m_now = 0;
            m_owed = 0;
            QMetaObject::invokeMethod(list, "movementStarted");
            start();
        }
        return true;
    }

protected:
    void updateCurrentTime(int now) override {
        m_owed += (now - m_now) / 1000.0;
        m_now = now;
        if (!m_list) return stop();
        const QQuickWindow *window = m_list->window();
        // in whole screen refreshes, since the time between two is reported some ms off
        const double picture = 1 / qMax(30.0, window && window->screen() ? window->screen()->refreshRate() : 60.0);
        if (m_owed < picture * 0.4) return;
        const double passed = picture * qMax(1.0, std::round(m_owed / picture));
        m_owed = qBound(-picture / 2, m_owed - passed, picture / 2);
        if (elsewhere()) return stop();
        const double grain = window ? 1 / window->effectiveDevicePixelRatio() : 1;
        const double haste = Settings::instance().reduceMotion() ? 1e4 : m_fine ? 55 : 24;
        const auto [left, right] = ends(m_list, Qt::Horizontal);
        const auto [top, bottom] = ends(m_list, Qt::Vertical);
        const bool there = m_across.step(passed, haste, grain, left, right) & m_down.step(passed, haste, grain, top, bottom);
        if (m_list->contentX() != m_across.shown) m_list->setContentX(m_across.shown);
        if (m_list->contentY() != m_down.shown) m_list->setContentY(m_down.shown);
        m_across.shown = m_list->contentX();
        m_down.shown = m_list->contentY();
        if (there) stop();
    }
    void updateState(State state, State) override {
        if (state == Stopped && m_list) QMetaObject::invokeMethod(m_list, "movementEnded");
    }

private:
    struct Way {
        double at = 0, to = 0, speed = 0, shown = 0;
        void rest(double place) { at = to = shown = place; speed = 0; }
        bool push(double by, double first, double last) {
            if ((to - at) * by < 0) to = at;
            const double goal = qBound(first, to + by, qMax(first, last));
            const bool goes = by != 0 && qAbs(goal - at) > 0.5;
            if (goes) to = goal;
            return goes;
        }
        // a spring that never swings over, shown in the screen's own pixels
        bool step(double passed, double haste, double grain, double first, double last) {
            to = qBound(first, to, qMax(first, last));
            const double off = at - to, pull = (speed + haste * off) * passed, left = std::exp(-haste * passed);
            at = to + (off + pull) * left;
            speed = (speed - haste * pull) * left;
            const bool there = qAbs(at - to) < grain / 2 && qAbs(speed) < 8;
            if (there) rest(to);
            else shown = std::round(at / grain) * grain;
            return there;
        }
    };
    bool elsewhere() const { return qAbs(m_list->contentX() - m_across.shown) > 1 || qAbs(m_list->contentY() - m_down.shown) > 1; }
    static std::pair<double, double> ends(const QQuickFlickable *list, Qt::Orientation way) {
        if (way == Qt::Horizontal) {
            const double first = list->originX() - list->leftMargin();
            return {first, qMax(first, list->originX() + list->contentWidth() + list->rightMargin() - list->width())};
        }
        const double first = list->originY() - list->topMargin();
        return {first, qMax(first, list->originY() + list->contentHeight() + list->bottomMargin() - list->height())};
    }

    QPointer<QQuickFlickable> m_list;
    Way m_across, m_down;
    QElapsedTimer m_turned, m_touched;
    int m_now = 0;
    // seconds that no step has made up for yet
    double m_owed = 0;
    bool m_fine = false;
};
}

bool MainWindow::turnList(QObject *list, QWheelEvent *wheel) {
    auto *flickable = qobject_cast<QQuickFlickable *>(list);
    if (!flickable || !flickable->isInteractive() || wheel->phase() != Qt::NoScrollPhase) return false;
    if (wheel->modifiers() & Qt::ControlModifier && list->metaObject()->indexOfMethod("sizeBy(QVariant,QVariant,QVariant)") >= 0) {
        const QPointF at = wheel->position();
        QMetaObject::invokeMethod(list, "sizeBy", Q_ARG(QVariant, wheel->angleDelta().y() / 120.0), Q_ARG(QVariant, at.x()), Q_ARG(QVariant, at.y()));
        wheel->accept();
        return true;
    }
    static ListGlide glide;
    wheel->setAccepted(glide.turn(flickable, wheel));
    return true;
}

Application::Application(const QString &launchPath)
    : m_results(this)
    , m_library(this)
    , m_libraryProxyModel(&m_library)
    , m_playlist(this)
    , m_downloads(this)
{
    Log::mark("app-members");
    REGISTER_QML_SINGLETON(Application, this);
    REGISTER_QML_SINGLETON(MainWindow, &MainWindow::instance());
    REGISTER_QML_SINGLETON(Settings, &Settings::instance());
    MainWindow::instance().installPointerFilter();
    // a click in a test opens nothing on the desktop
    if (Platform::quiet())
        for (const char *scheme : {"http", "https", "file"}) QDesktopServices::setUrlHandler(QLatin1String(scheme), this, "keepIn");

    xmlInitParser();
    new HlsProxy(this);
    DanmakuAss::pruneCache(Settings::tempDir() + QStringLiteral("/danmaku"));
    DanmakuAss::pruneCache(Settings::tempDir() + QStringLiteral("/danmaku/kept"));
    DanmakuAss::pruneCache(Settings::tempDir() + QStringLiteral("/subtitles"), 0);
    DanmakuAss::pruneCache(Settings::tempDir() + QStringLiteral("/downloadsubs"));
    // left by a quit while a video's own subtitles were still read
    const QDir temp(Settings::tempDir());
    for (const QString &left : temp.entryList({QStringLiteral("tracks*")}, QDir::Dirs)) QDir(temp.filePath(left)).removeRecursively();
    m_libraryProxyModel.setSourceModel(&m_library);
    m_logView.setSourceModel(&Log::logListModel);

    QList<Provider *> providers{
        new Anikoto, new Bilibili, new Iyf, new AnimePahe, new Olevod,
        new AllAnime, new Duboku, new PStream,
    };
    m_providers.setProviders(std::move(providers));
    Log::mark("app-providers");

    m_downloads.restoreQueue();
    Log::mark("app-downloads");

    m_trackers.setTrackers({ new Trakt, new AniList, new Mal, new Kitsu, new Simkl, new Bangumi });
    Log::mark("app-trackers");
    connect(&m_library, &Library::newEpisodesFound, this, &Application::announceNewEpisodes);
    // sound ends with the window; the player itself shuts down after the saves, which still read it
    connect(qApp, &QCoreApplication::aboutToQuit, this, [this] {
        m_watchedFiles.removeIf([this](const QString &path) { return m_playlist.uses(path); });
        if (const QString path = m_playlist.watchedFile();
            !path.isEmpty() && Settings::instance().deleteWatched() && m_downloads.owns(path))
            m_watchedFiles.insert(path);
        MpvPlayer *player = MpvPlayer::instance();
        if (!player) return;
        // the pause lands after flush, so the place saved at close needs a run due before it
        if (player->state() == MpvPlayer::Playing) m_mangayomi.requestSync();
        player->pause();
    });
    connect(qApp, &QCoreApplication::aboutToQuit, &m_mangayomi, &MangayomiSync::flush);
    connect(qGuiApp, &QGuiApplication::applicationStateChanged, &m_mangayomi, [this](Qt::ApplicationState state) {
        if (state == Qt::ApplicationActive) m_mangayomi.syncIfStale();
    });
    connect(&m_mangayomi, &MangayomiSync::pairFinished, this, [](bool ok, const QString &message) {
        if (ok) MainWindow::instance().reportDone(message);
        else MainWindow::instance().reportWarning(message, tr("Mangayomi sync"));
    });
    const auto refreshList = [this](const QString &link) {
        m_playlist.refreshList(link);
        if (m_show.show().link == link) m_show.onPlaybackIndexChanged();
    };
    connect(&m_mangayomi, &MangayomiSync::listUpdated, this, refreshList);
    connect(&m_library, &Library::listReread, this, refreshList);
    // queued, so a list that opened at the old place takes the new one after
    connect(&m_mangayomi, &MangayomiSync::placeMoved, this, [this](const QString &link, int row) {
        const auto list = m_library.openList(link);
        // not a move the pull's write rolled back, or one a later move replaced
        if (!list || !list->isValidIndex(row) || m_playlist.isPlaying(link)
            || m_library.savedEntry(link).lastWatchedIndex != row)
            return;
        list->setCurrentIndex(row);
        if (m_show.show().link == link) m_show.onPlaybackIndexChanged();
    }, Qt::QueuedConnection);
    connect(&m_stored, &StoredData::copying, &m_mangayomi, &MangayomiSync::hold);
    connect(&m_stored, &StoredData::copied, &m_mangayomi, &MangayomiSync::release);
    connect(&m_stored, &StoredData::serversChanged, &m_providers, &ProviderList::takeServers);
    connect(&m_stored, &StoredData::taken, this, [this] {
        m_providers.takeServers();
        m_providers.takeOrder();
        m_downloads.setMaxDownloads(Settings::instance().get(Config::MaxDownloads));
    });
    connect(&m_providers, &ProviderList::sitesChecked, this, [this](const QStringList &failed) {
        if (failed.isEmpty()) return;
        m_library.addNotification(QStringLiteral("provider"), tr("%1 did not respond.").arg(failed.join(QStringLiteral(", "))),
                                  tr("Run a test search in Settings > Sites."), QString());
    });
    connect(&m_downloads, &DownloadQueue::downloadFinished, this, [this](const QString &path, const QString &title) {
        m_library.notifyDownloaded(path, title, m_downloads.keptFor(path).showTitle);
    });
    connect(&m_downloads, &DownloadQueue::trashed, &m_library, &Library::forgetLocalProgress);
    connect(&m_downloads, &DownloadQueue::overviewChanged, this, [this] { Platform::keepSystemAwake(m_downloads.busy()); });
    m_downloads.siteOf = [this](const QString &showLink) { return m_library.savedEntry(showLink).provider; };
    connect(&m_playlist, &Playlist::frameLeft, &m_keepsakes, &Keepsakes::keepFrame);
    connect(&m_playlist, &Playlist::photoTaken, &m_keepsakes, &Keepsakes::addPhoto);
    connect(&m_playlist, &Playlist::watchedFileLeft, this, [this](const QString &path) {
        if (!Settings::instance().deleteWatched() || !m_downloads.owns(path)) return;
        m_watchedFiles.insert(path);
        if (!m_undoableFiles.contains(path)) QTimer::singleShot(2000, this, [this, path] { dropWatched(path); });
    });
    m_downloads.playerFirst = [this] {
        MpvPlayer *player = MpvPlayer::instance();
        return player && player->shortOfVideo(m_playlist.isLoading());
    };

    connect(&m_playlist, &Playlist::episodeCompleted, this, &Application::pushWatched);
    m_links.showOf = [this](const QString &link) { return trackedShow(link); };
    m_links.isUnmarked = [this](const QString &link, int through) { return isUnmarked(link, through); };
    connect(&m_links, &TrackerLinks::pushFinished, this,
            [this](const QString &tracker, const QString &showLink, bool ok, const QString &error, const QVariantMap &entry, bool automatic) {
                if (ok) return;
                // nobody asked for an automatic one just now, so only the bell hears of it
                if (automatic) m_library.notifyTrackerFailure(tracker, showLink, entry.value("through").toInt(), error);
                // the tracker tab says it beside the entry
                else if (MainWindow::instance().page() != MainWindow::Details || m_links.inView() != showLink)
                    MainWindow::instance().reportWarning(error, tracker);
            });
    connect(&m_trackers, &TrackerList::changed, this, [this] {
        const QStringList now = m_trackers.authenticatedNames();
        if (std::exchange(m_signedIn, now) != now && !m_show.link().isEmpty()) m_links.settle(m_show.link());
    });

    m_playlist.setEpisodeResumeLookup([this](const QSharedPointer<PlaylistItem> &playlist) {
        m_library.restoreEpisodeProgress(playlist);
    });
    m_playlist.setSyncHooks({
        [this](const QString &link, const QString &service) { return m_library.syncState(link, service); },
        [this](const QString &link, const QString &service, const Library::SyncState &state) {
            m_library.setSyncState(link, service, state);
        },
        [this](const QString &link, const QString &service, double seconds, double duration) {
            m_library.queueSyncOutbox(link, service, seconds, duration);
        },
        [this](const QString &service) { return m_library.syncOutbox(service); },
        [this](const QString &service, const Library::OutboxEntry &entry) {
            m_library.removeFromSyncOutbox(service, entry);
        },
    });
    connect(&m_playlist, &Playlist::remoteResumeResolved, this, [](QString, double seconds) {
        if (auto *mpv = MpvPlayer::instance(); mpv && seconds > mpv->preciseTime() + 5.0) {
            const QString reload = Shortcuts::firstKey(QStringLiteral("reload"));
            mpv->showText(reload.isEmpty() ? tr("Your account is further ahead. Reload to resume there.")
                                           : tr("Your account is further ahead. Press %1 to resume there.").arg(reload),
                          QStringLiteral("history"));
        }
    });
    connect(&m_playlist, &Playlist::metadataLoaded, &m_library, &Library::cacheHistoryMeta);
    connect(&m_show, &CurrentShow::episodeMarked, &m_library, [this](const QString &link, int index, double progress) {
        m_library.updateProgress(link, index, progress);
    });
    connect(&m_show, &CurrentShow::episodeMarked, this, [this](const QString &link) { m_playlist.refreshList(link); });
    m_show.setEpisodeMerger([this](const QSharedPointer<PlaylistItem> &list, const QSharedPointer<PlaylistItem> &fresh) {
        return m_playlist.mergeEpisodes(list, fresh);
    });
    connect(&m_playlist, &Playlist::rowsInserted, &m_show, [this] { m_show.useList(m_playlist.find(m_show.link())); });

    connect(&m_library, &Library::downloadsRelinked, &m_downloads, &DownloadQueue::forgetKept);
    m_playlist.setDownloadLookup([this](const PlaylistItem &show, const PlaylistItem &episode) {
        return m_downloads.fileOf(show.name, show.link, episode);
    });
    m_show.setRelink([this](const QString &asked, const QString &link) { return relink(asked, link); });
    m_playlist.setRelink([this](const QString &asked, const QString &link) { return relink(asked, link); });
    m_playlist.setKeptLookup([this](const QString &path) {
        const DownloadQueue::Kept kept = m_downloads.keptFor(path);
        return Playlist::KeptEpisode{kept.valid, kept.showLink, kept.provider, kept.showTitle, kept.cover,
                                     kept.episodeLink, kept.episodeIndex, kept.episodeNumber, kept.extra,
                                     m_library.episodeProgress(kept.showLink, kept.episodeLink, kept.episodeIndex)};
    });
    m_playlist.setLocalResumeLookup([this](const QString &folder) {
        return m_library.localFolderProgress(folder);
    });
    connect(&m_playlist, &Playlist::localProgressUpdated,
            &m_library,  &Library::updateLocalProgress);
    connect(&m_playlist, &Playlist::localProgressStale,
            &m_library,  &Library::forgetLocalProgress);

    m_launchPath = launchPath;
    m_launchedToPlay = !launchPath.isEmpty();
    // no picture comes while the window starts out of sight
    if (m_launchedToPlay) QTimer::singleShot(3000, this, &Application::openLaunched);

    connect(&m_playlist, &Playlist::progressUpdated,
            &m_library,  &Library::updatePlayedProgress);

    connect(&m_playlist, &Playlist::progressUpdated,
            &m_show, [this](const QString &link, int, double) {
                if (m_show.show().link == link) m_show.onPlaybackIndexChanged();
            });
    connect(&m_playlist, &Playlist::watchCounted, &m_library, &Library::addWatchTime);

    connect(&m_playlist, &Playlist::episodeStarted,
            &m_library, &Library::recordHistory);

    connect(&m_playlist, &Playlist::currentItemChanged, this,
            [this](const QModelIndex &index) {
                auto *item = static_cast<PlaylistItem *>(index.internalPointer());
                m_skipTimes.onCurrentItemChanged(item);
                m_discordPresence.onCurrentItemChanged(m_playlist.isPlayPrivate() ? nullptr : item);
                m_show.onPlaybackIndexChanged();
            });

    connect(&m_playlist, &Playlist::privateViewingChanged, this, [this] {
        if (m_playlist.isPlayPrivate()) m_discordPresence.onCurrentItemChanged(nullptr);
    });

    connect(&m_library, &Library::fetchedAllEpCounts,
            &m_libraryProxyModel, &LibraryProxyModel::refreshFilter);

    // ends a failed or cancelled check; after a good load showChanged, queued first, has used it
    connect(&m_show, &CurrentShow::isLoadingChanged, this, [this] { if (!m_show.isLoading()) m_checkedLink.clear(); });
    // Continue and the watched counts read the threshold when worked out
    connect(&Settings::instance(), &Settings::watchedPercentChanged, &m_show, &CurrentShow::onPlaybackIndexChanged);
    connect(&m_show, &CurrentShow::notLoaded, this, [this](const QString &link, const QString &message) {
        if (!m_playlist.isAwaiting(link)) return;
        // away from the site, the file downloaded for it plays, and Next goes on to the next one there
        if (const QString file = downloadToResume(link, m_resumeFromStart); !file.isEmpty()) {
            m_playlist.dropAwaited();
            m_playlist.openUrl(QUrl::fromLocalFile(file), true);
            return;
        }
        m_playlist.giveUp(message, tr("Could not load show"), [this, link, fromStart = m_resumeFromStart] { resumeFromHistory(link, fromStart); });
    });
    connect(&m_show, &CurrentShow::showChanged, this, [this]() {
        // one still loading holds only what the library or a site's list knew
        if (!m_show.isLoaded()) return;
        const ShowData &show = m_show.show();
        m_library.updateShowCover(show.link, show.coverUrl);
        m_library.updateShowTitle(show.link, show.title);
        m_library.updateShowType(show.link, show.type);
        auto playlist = m_show.playlist();
        m_library.restoreEpisodeProgress(playlist);
        // Continue was worked out before the rows past the place had their marks
        m_show.onPlaybackIndexChanged();
        m_links.settle(show.link);
        m_library.cacheHistoryMeta(show.link, show.title, show.coverUrl,
                                   show.provider ? show.provider->name() : QString(),
                                   playlist ? playlist->episodeCount() : 0, show.type,
                                   show.airs(QDate::currentDate()) ? 0 : show.ended());
        if (playlist) m_library.raiseEpisodeCount(show.link, playlist->episodeCount(), playlist.data());
        if (m_playlist.isAwaiting(show.link)) {
            continueWatching(m_resumeFromStart);
            // one with no episodes yet has its page to say so
            if (m_playlist.isAwaiting(show.link)) {
                m_playlist.dropAwaited();
                MainWindow::instance().navigateTo(MainWindow::Details);
            }
        }
        if (const QString checked = std::exchange(m_checkedLink, {}); !checked.isEmpty() && checked == show.link) {
            const int added = m_show.episodeCount() - m_checkedCount;
            MainWindow::instance().reportInfo(added <= 0 ? tr("No new episodes.")
                                              : added == 1 ? tr("1 new episode.") : tr("%1 new episodes.").arg(added));
        }
    });

    std::setlocale(LC_NUMERIC, "C");
    QQuickStyle::setStyle("Universal");

    connect(&m_results, &SearchResults::countChanged, this, [seen = false](int count) mutable {
        if (seen || count <= 0) return;
        seen = true;
        Log::mark("browse-first-results");
    });
    browse(QString());
    Log::mark("app-end");
}

bool Application::isNewerVersion(const QString &latest, const QString &current) {
    return QVersionNumber::fromString(latest).normalized() > QVersionNumber::fromString(current).normalized();
}

// after the first frame, since the player wakes the fast graphics card, which holds the window up
void Application::openLaunched() {
    if (m_launchPath.isEmpty()) return;
    openArgument(std::exchange(m_launchPath, {}));
    emit launchOpened();
}

void Application::afterFirstFrame() {
    if (std::exchange(m_afterFirstFrameDone, true)) return;
    m_library.maintain();
    m_downloads.pruneMissing();
    m_keepsakes.fullScore = [this](const QString &service) { return m_trackers.scoreScale(service).value(QStringLiteral("max")).toDouble(); };
    m_keepsakes.largePoster = [this](const QString &title, int showType, const CancelToken &cancel) {
        const bool anime = showType == ShowData::Anime || showType == ShowData::None;
        if (anime) {
            Client client = Client(cancel, false).withSession(QStringLiteral("anilist"));
            if (const QString found = SkipTimes::poster(client, title); !found.isEmpty()) return found;
        }
        const auto *tmdb = dynamic_cast<const PStream *>(m_providers.byName(QStringLiteral("P-Stream")));
        Client client(cancel);
        return tmdb && showType != ShowData::Anime ? tmdb->poster(&client, title) : QString();
    };
    QTimer::singleShot(5000, this, [this] {
        m_keepsakes.countStickers();
        if (!Platform::quiet() && Settings::instance().get(Config::UpdateCheck)) checkForUpdates(false);
    });
}

void Application::keepIn(const QUrl &url) const { logInfo() << "Application" << "Not opened in a quiet run:" << url.toDisplayString(); }

QString Application::savePicture(QQuickItemGrabResult *shot, const QString &name) const {
    const QString title = QStringLiteral("%1 %2.png").arg(DownloadQueue::cleanFolderName(name), QDateTime::currentDateTime().toString(QStringLiteral("yyyy-MM-dd HH-mm-ss")));
    for (int i = 0; shot && i < 2; ++i) {
        const QDir folder(Settings::picturesDir());
        folder.mkpath(QStringLiteral("."));
        if (const QString file = folder.filePath(title); shot->saveToFile(file)) return file;
        // Windows may guard Pictures against programs it does not know
        Settings::leavePictures();
    }
    MainWindow::instance().reportWarning(tr("The picture could not be saved to %1.").arg(QDir::toNativeSeparators(Settings::picturesDir())), tr("Picture"));
    return {};
}

void Application::copyPicture(QQuickItemGrabResult *shot) const {
    if (!shot || shot->image().isNull()) return;
    QGuiApplication::clipboard()->setImage(shot->image());
    MainWindow::instance().reportDone(tr("Copied to the clipboard."));
}

void Application::setPointer(QQuickItem *item, const QUrl &picture, double x, double y) const {
    if (!item) return;
    QPixmap shape(QStringLiteral(":%1").arg(picture.path()));
    if (picture.isEmpty() || shape.isNull()) return item->unsetCursor();
    const double grain = item->window() ? item->window()->effectiveDevicePixelRatio() : 1;
    shape = shape.scaled(QSize(32, 32) * grain, Qt::KeepAspectRatio, Qt::SmoothTransformation);
    shape.setDevicePixelRatio(grain);
    item->setCursor(QCursor(shape, qRound(x), qRound(y)));
}

bool Application::emptyAt(QQuickItem *item, double x, double y) const {
    const QQuickWindow *window = item ? item->window() : nullptr;
    if (!window) return false;
    // an open popup takes every press, and lies in the overlay with the messages
    for (const QQuickItem *layer : window->contentItem()->childItems())
        if (layer->inherits("QQuickOverlay"))
            for (const QQuickItem *popup : layer->childItems())
                if (popup->inherits("QQuickPopupItem") && popup->isVisible() && !(popup->parent() && popup->parent()->inherits("QQuickToolTip"))) return false;
    const QPointF at = item->mapToScene({x, y});
    const std::function<bool(QQuickItem *)> taken = [&](QQuickItem *one) {
        // the player lies under every page
        if (one == item || !one->isVisible() || one->opacity() < 0.02 || one->inherits("MpvPlayer")) return false;
        const QPointF here = one->mapFromScene(at);
        const bool inside = one->contains(here);
        if (one->clip() && !inside) return false;
        for (QQuickItem *child : one->childItems())
            if (taken(child)) return true;
        // one nearly as wide as the item is a backdrop unless it shows a hand
        const auto pointing = [](const QObject *what) { return what->property("cursorShape").toInt() == Qt::PointingHandCursor; };
        // child items were asked already, so only the handlers among the children speak for it
        const auto pointed = [&](const QObject *child) { return !child->inherits("QQuickItem") && pointing(child); };
        if (!inside || one->inherits("QQuickFlickable")
            || (one->width() > item->width() * 0.9 && !pointing(one) && std::ranges::none_of(one->children(), pointed))) return false;
        if (one->inherits("QQuickText")) {
            const double words = one->property("contentWidth").toDouble(), spare = one->width() - words;
            const int side = one->property("effectiveHorizontalAlignment").toInt();
            const double left = side == Qt::AlignRight ? spare : side == Qt::AlignHCenter ? spare / 2 : 0;
            return words > 0 && here.x() >= left && here.x() <= left + words && here.y() <= one->property("contentHeight").toDouble();
        }
        if (one->acceptedMouseButtons().testFlag(Qt::LeftButton)) return true;
        return std::ranges::any_of(one->children(), [](const QObject *child) {
            return child->inherits("QQuickPointerHandler") && !child->inherits("QQuickHoverHandler") && !child->inherits("QQuickPointHandler")
                   && !child->inherits("QQuickWheelHandler") && child->property("enabled").toBool();
        });
    };
    return !taken(window->contentItem());
}

QString Application::diagnostics() const {
    static const QString gpu = QString::fromUtf8(VideoOutput::highPerformanceAdapter());
    QStringList lines{QStringLiteral("AoWave %1 · %2 (%3)").arg(QStringLiteral(APP_VERSION), QSysInfo::prettyProductName(),
                                                                      QSysInfo::kernelVersion())};
    if (!gpu.isEmpty()) lines << QStringLiteral("GPU: %1").arg(gpu);
    const MpvPlayer *player = MpvPlayer::instance();
    if (const QString status = player ? player->upscalerStatus() : QString(); !status.isEmpty())
        lines << QStringLiteral("Upscaler: %1").arg(status);
    lines << toolVersions();
    return lines.join(QLatin1Char('\n'));
}

QString Application::toolVersions() const {
    QStringList lines;
    if (!m_ytdlpVersion.isEmpty()) lines << QStringLiteral("yt-dlp ") + m_ytdlpVersion;
    lines << m_tools;
    if (MpvPlayer *player = MpvPlayer::instance())
        if (const std::string mpv = player->handle().get_string("mpv-version"); !mpv.empty()) lines << QString::fromStdString(mpv);
    lines << QStringLiteral("Qt ") + QString::fromLatin1(qVersion());
    return lines.join(QLatin1Char('\n'));
}

void Application::readToolVersions() {
    if (m_ytdlpVersion.isEmpty() && !m_ytdlpBusy) refreshYtdlpVersion();
    if (!m_tools.isEmpty() || m_toolsFuture.isRunning()) return;
    m_toolsFuture = QtConcurrent::run([this, closing = m_closing] {
        const auto firstLine = [&closing](const QString &tool, const QString &argument) {
            QProcess process;
            process.setProcessChannelMode(QProcess::MergedChannels);
            process.start(Settings::toolPath(tool), {argument});
            Platform::runToEnd(process, 5000, [&closing] { return closing.isCancelled(); });
            return QString::fromUtf8(process.readAll()).section(QLatin1Char('\n'), 0, 0).trimmed();
        };
        static const QRegularExpression ffmpegVersion(QStringLiteral("^ffmpeg version (\\S+)"));
        QStringList tools;
        if (const auto match = ffmpegVersion.match(firstLine(QStringLiteral("ffmpeg.exe"), QStringLiteral("-version")));
            match.hasMatch())
            tools << QStringLiteral("ffmpeg ") + match.captured(1);
        if (QString line = firstLine(QStringLiteral("N_m3u8DL-RE.exe"), QStringLiteral("--version")); !line.isEmpty())
            tools << QStringLiteral("N_m3u8DL-RE ") + line.remove(QStringLiteral("N_m3u8DL-RE"), Qt::CaseInsensitive).trimmed();
        QMetaObject::invokeMethod(this, [this, tools] {
            m_tools = tools;
            emit toolVersionsChanged();
        }, Qt::QueuedConnection);
    });
}

void Application::checkForUpdates(bool manual) {
    if (m_updateChecking) return;
    m_updateChecking = true;
    emit updateCheckingChanged();
    m_updateFuture = QtConcurrent::run([this, cancel = m_closing, manual]() {
        Client client(cancel, false);
        // a forged answer could point at someone else's download
        client.setStrictTls(true);
        auto resp = client.get("https://api.github.com/repos/jeffx13/AoWave/releases/latest",
                               {{"Accept", "application/vnd.github+json"}, {"User-Agent", APP_NAME}});
        if (cancel.isCancelled()) return;
        auto obj = resp.toJsonObject();
        QString latest = obj.value("tag_name").toString();
        if (latest.startsWith('v') || latest.startsWith('V')) latest = latest.mid(1);
        const bool noRelease = resp.code == 404;
        const bool failed = latest.isEmpty() && !noRelease;
        const bool newer = !failed && isNewerVersion(latest, QStringLiteral(APP_VERSION));

        const QUrl page(obj.value("html_url").toString());
        const QString url = page.scheme() == QLatin1String("https") && page.host() == QLatin1String("github.com")
                                    && page.path().startsWith(QLatin1String("/jeffx13/AoWave/"))
                                ? page.toString()
                                : QStringLiteral("https://github.com/jeffx13/AoWave/releases");
        QMetaObject::invokeMethod(this, [this, latest, url, cancel, manual, failed, noRelease, newer]() {
            if (cancel.isCancelled()) return;
            m_updateChecking = false;
            emit updateCheckingChanged();
            if (newer && (manual || latest != Settings::instance().get(Config::UpdateDismissed))) {
                m_updateVersion = latest;
                m_updateUrl = url;
                emit updateChanged();
            }
            if (!manual) return;
            auto &window = MainWindow::instance();
            if (failed) window.reportWarning(tr("Could not check for updates. Try again later."), tr("Updates"));
            else if (noRelease) window.reportInfo(tr("No release yet."));
            else if (newer) window.reportInfo(tr("Version %1 is available.").arg(latest));
            else window.reportDone(tr("You are up to date."));
        }, Qt::QueuedConnection);
    });
}

void Application::runYtdlp(const QStringList &arguments, std::function<void(bool, const QString &)> done) {
    const QString exe = Settings::toolPath(QStringLiteral("yt-dlp.exe"));
    if (m_ytdlpBusy) return;
    if (!QFileInfo::exists(exe)) {
        m_ytdlpStatus = tr("yt-dlp.exe is not next to the app");
        emit ytdlpStatusChanged();
        return;
    }
    auto *process = new QProcess(this);
    process->setProcessChannelMode(QProcess::MergedChannels);
    // yt-dlp starts another of itself, which a kill or a quit would leave running
    const auto job = std::make_shared<std::shared_ptr<void>>();
    const auto finish = [this, process, job, done](bool ok) {
        // the updater's own helper removes the old exe after it has ended
        Platform::letJobGo(*job);
        job->reset();
        process->deleteLater();
        m_ytdlpBusy = false;
        done(ok, QString::fromUtf8(process->readAll()).trimmed());
        emit ytdlpStatusChanged();
    };
    connect(process, &QProcess::finished, this, [finish](int code, QProcess::ExitStatus status) {
        finish(status == QProcess::NormalExit && code == 0);
    });
    connect(process, &QProcess::errorOccurred, this, [finish](QProcess::ProcessError error) {
        if (error == QProcess::FailedToStart) finish(false);
    });
    m_ytdlpBusy = true;
    emit ytdlpStatusChanged();
    process->start(exe, arguments);
    *job = Platform::processJob(process->processId());
    // a stalled update would keep the buttons busy for good
    QTimer::singleShot(5 * 60 * 1000, process, [process, job] {
        job->reset();
        process->kill();
    });
}

void Application::refreshYtdlpVersion() {
    runYtdlp({QStringLiteral("--version")}, [this](bool ok, const QString &output) {
        m_ytdlpStatus = ok ? tr("Version %1").arg(output) : tr("yt-dlp did not run");
        m_ytdlpVersion = ok ? output : QString();
        emit toolVersionsChanged();
    });
}

void Application::updateYtdlp() {
    runYtdlp({QStringLiteral("-U")}, [this](bool, const QString &output) {
        m_ytdlpStatus = output.section(QLatin1Char('\n'), -1).trimmed();
        YtDlp::forgetVersion();
        applyJsRuntime(QStringLiteral("saved"));
        runYtdlp({QStringLiteral("--version")}, [this](bool ok, const QString &version) {
            m_ytdlpVersion = ok ? version : QString();
            emit toolVersionsChanged();
        });
    });
}

void Application::useJsRuntime(const QUrl &file) {
    const QString path = QDir::toNativeSeparators(file.toLocalFile());
    const QString name = QFileInfo(path).baseName().toLower();
    if (name != QLatin1String("node") && name != QLatin1String("deno")) {
        MainWindow::instance().reportError(tr("Pick deno.exe or node.exe."), tr("JavaScript runtime"));
        return;
    }
    applyJsRuntime(name + QLatin1Char(':') + path);
}

void Application::applyJsRuntime(const QString &how) {
    if (m_jsRuntimeBusy) return;
    m_jsRuntimeBusy = true;
    emit jsRuntimeChanged();
    const QString saved = Settings::instance().get(Config::YtdlpJsRuntime);
    struct Found { QString runtime, version; };
    auto *watcher = new QFutureWatcher<Found>(this);
    connect(watcher, &QFutureWatcher<Found>::finished, this, [this, watcher, how, saved] {
        watcher->deleteLater();
        const Found found = watcher->result();
        m_jsRuntimeBusy = false;
        const bool picked = how != QLatin1String("saved") && how != QLatin1String("find");
        if (found.version.isEmpty() && picked)
            MainWindow::instance().reportError(tr("That file does not run or is too old. yt-dlp needs Deno 2.3+ or Node "
                                                "22+."), tr("JavaScript runtime"));
        const QString runtime = !found.version.isEmpty() ? found.runtime : saved;
        if (runtime != saved) Settings::instance().set(Config::YtdlpJsRuntime, runtime);

        const QString name = runtime.section(QLatin1Char(':'), 0, 0);
        const QString shown = name == QLatin1String("deno") ? QStringLiteral("Deno") : QStringLiteral("Node");
        const QString version = found.runtime == runtime ? found.version : QString();
        m_jsRuntime = runtime.isEmpty() ? QString()
            : (version.isEmpty() ? shown : shown + QLatin1Char(' ') + version) + QStringLiteral(" · ")
                  + runtime.section(QLatin1Char(':'), 1);
        const QStringList arguments = YtDlp::runtimeArguments(runtime);
        if (auto *mpv = MpvPlayer::instance())
            mpv->setMpvProperty(QStringLiteral("ytdl-raw-options"),
                                arguments.isEmpty() ? QString() : QStringLiteral("js-runtimes=") + arguments.last());
        emit jsRuntimeChanged();
    });
    watcher->setFuture(QtConcurrent::run([how, saved]() -> Found {
        QString runtime = how == QLatin1String("find") || (how == QLatin1String("saved") && saved.isEmpty())
                              ? YtDlp::findJsRuntime()
                              : how == QLatin1String("saved") ? saved : how;
        return {runtime, YtDlp::runtimeVersion(runtime)};
    }));
}

void Application::dismissUpdate() {
    Settings::instance().set(Config::UpdateDismissed, m_updateVersion);
    m_updateVersion.clear();
    m_updateUrl.clear();
    emit updateChanged();
}

void Application::finish() {
    m_closing.cancel();
    if (MpvPlayer *player = MpvPlayer::instance()) player->finish();
    m_playlist.finish();
    m_downloads.finish();
    m_stored.finish();
    m_trackers.finish();
    m_keepsakes.finish();
    waitFor(m_migrateFuture, "Application migrate");
    m_library.finish();
}

Application::~Application() {
    m_closing.cancel();
    m_listRuns.waitAll("Application lists of picked shows");
    waitFor(m_updateFuture, "Application update check");
    waitFor(m_migrateFuture, "Application migrate");
    waitFor(m_toolsFuture, "Application tool versions");
    // the player has let go of them by now
    if (!m_watchedFiles.isEmpty()) m_library.trashFiles(m_watchedFiles.values(), true);
    xmlCleanupParser();
}

// the player, or its seek previews, can hold the file a moment longer
void Application::dropWatched(const QString &path, int tries) {
    if (!m_watchedFiles.contains(path)) return;
    const bool playing = m_playlist.uses(path);
    if (!playing && m_library.trashFiles({path}, tries > 1) == 0 && QFileInfo::exists(path) && tries > 1) {
        QTimer::singleShot(5000, this, [this, path, tries] { dropWatched(path, tries - 1); });
        return;
    }
    m_watchedFiles.remove(path);
    if (playing || QFileInfo::exists(path)) return;
    logInfo() << "Downloads" << "watched, so it went to the Recycle Bin:" << QFileInfo(path).fileName();
    m_downloads.pruneMissing();
}

static void applyFontFamily(QQuickItem *item, const QString &from, const QString &to) {
    if (item->metaObject()->indexOfProperty("font") >= 0) {
        QFont font = item->property("font").value<QFont>();
        if (font.family() == from) {
            font.setFamily(to);
            item->setProperty("font", font);
        }
    }
    for (QQuickItem *child : item->childItems()) applyFontFamily(child, from, to);
}

void Application::setFont() {
    const auto update = [current = std::make_shared<QString>()](bool live) {
        const Settings &settings = Settings::instance();
        QFont font(settings.appFont().isEmpty() ? Hans::family(settings.simplifyChinese()) : settings.appFont());
        font.setPixelSize(20);
        const QString previous = std::exchange(*current, font.family());
        if (live && previous == font.family()) return;
        QGuiApplication::setFont(font);
        if (!live) return;
        for (QWindow *window : QGuiApplication::allWindows())
            if (auto *quick = qobject_cast<QQuickWindow *>(window)) applyFontFamily(quick->contentItem(), previous, font.family());
    };
    connect(&Settings::instance(), &Settings::appFontChanged, this, [update] { update(true); });
    connect(&Settings::instance(), &Settings::simplifyChineseChanged, this, [update] {
        update(true);
        emit Settings::instance().danmakuStyleChanged();
    });
    update(false);

    // first text loads the font engine (250 ms), so a worker does it
    QThreadPool::globalInstance()->start([font = QGuiApplication::font()] {
        QFontMetricsF(font).horizontalAdvance(QStringLiteral("Hg 0123 Aa 日本語 한국어"));
        Log::mark("font-warm");
    });
}

void Application::reportMissingProvider(const QString &provider, const QString &title) {
    MainWindow::instance().reportError(
        tr("%1 comes from %2, which is no longer available. Use Migrate provider in the library to move it.").arg(title, provider),
        tr("Provider not available"));
}

static QString newEpisodesText(const QVariantMap &show) {
    const auto text = [&show](const char *key) { return show.value(QLatin1String(key)).toString(); };
    const int added = show.value(QStringLiteral("added")).toInt(), extras = show.value(QStringLiteral("extras")).toInt();
    if (added > 1) return Application::tr("%1 new episodes.").arg(added);
    if (added <= 0) return extras > 1 ? Application::tr("%1 new extras.").arg(extras) : Application::tr("%1 is out.").arg(text("extraLabel"));
    if (!text("label").isEmpty()) return Application::tr("%1 is out.").arg(text("label"));
    const QStringList newest = text("newest").split(QLatin1Char(':'));
    if (newest.size() < 2) return Application::tr("Episode %1 is out.").arg(show.value(QStringLiteral("total")).toInt());
    return newest[0].toInt() > 1 ? Application::tr("Season %1, episode %2 is out.").arg(newest[0], newest[1])
                                 : Application::tr("Episode %1 is out.").arg(newest[1]);
}

void Application::announceNewEpisodes(const QVariantList &shows) {
    for (const QVariant &entry : shows) {
        const QVariantMap show = entry.toMap();
        m_library.addNotification(QStringLiteral("episode"), show.value(QStringLiteral("title")).toString(),
                                  newEpisodesText(show), show.value(QStringLiteral("link")).toString(),
                                  show.value(QStringLiteral("provider")).toString());
    }
    const QVariantMap only = shows.first().toMap();
    const QString first = only.value(QStringLiteral("title")).toString();
    QString title, message;
    if (shows.size() == 1) {
        title = only.value(QStringLiteral("added")).toInt() != 1 ? first : tr("New episode of %1").arg(first);
        message = newEpisodesText(only);
    } else {
        QStringList names;
        for (const QVariant &show : shows.mid(0, 3)) names << show.toMap().value(QStringLiteral("title")).toString();
        title = tr("New episodes");
        message = shows.size() > 3 ? tr("%1 and %2 more").arg(names.join(QStringLiteral(", "))).arg(shows.size() - 3)
                                   : names.join(QStringLiteral(", "));
    }
    MainWindow::instance().reportInfo(message, title);
    // the toast and the bell are enough while the window is in use
    if (m_covered || !Settings::instance().episodeNotifications() || qGuiApp->applicationState() == Qt::ApplicationActive) return;
    Platform::notify(title, message, [this] {
        MainWindow::instance().navigateTo(MainWindow::Library);
        showWindow();
    });
}

void Application::showWindow() {
    if (!m_window) return;
    m_window->setWindowStates(m_window->windowStates() & ~Qt::WindowMinimized);
    m_window->show();
    m_window->raise();
    m_window->requestActivate();
}

void Application::attachWindow(QWindow *window) {
    if (!window) return;
    m_window = window;
    if (auto *quick = qobject_cast<QQuickWindow *>(window)) {
        connect(quick, &QQuickWindow::frameSwapped, this, [this] {
            Log::mark("first-frame");
            QMetaObject::invokeMethod(this, [this] {
                openLaunched();
                afterFirstFrame();
                QThreadPool::globalInstance()->start(&VideoOutput::wakeGraphicsCard);
                QTimer::singleShot(3000, qApp, [] {
                    Log::mark("settled");
                    Platform::returnFreedMemory();
                });
                if (const int seconds = qEnvironmentVariableIntValue("AOWAVE_EXIT_AFTER_STARTUP"); seconds > 0)
                    QTimer::singleShot(seconds * 1000, m_window, &QWindow::close);
            }, Qt::QueuedConnection);
        }, Qt::ConnectionType(Qt::DirectConnection | Qt::SingleShotConnection));
    }
    QTimer::singleShot(30000, this, &Application::afterFirstFrame);
    QTimer::singleShot(3000, this, [this] { applyJsRuntime(QStringLiteral("saved")); });
    QTimer::singleShot(30000, this, [this] { m_providers.checkSites(Platform::quiet()); });
    const auto updateTitle = [this, window] {
        const QString show = m_playlist.currentShowName(), name = show.isEmpty() ? m_playlist.currentItemName() : show;
        window->setTitle(m_covered || name.isEmpty() ? QStringLiteral(APP_NAME) : name);
    };
    connect(&m_playlist, &Playlist::currentItemChanged, window, updateTitle, Qt::QueuedConnection);
    connect(this, &Application::coveredChanged, window, updateTitle);
    QTimer::singleShot(0, window, updateTitle);
    if (Platform::quiet()) return;
    HistoryModel *history = m_library.historyModel();
    connect(history, &QAbstractItemModel::modelReset, this, &Application::updateJumpList);
    connect(history, &QAbstractItemModel::rowsInserted, this, &Application::updateJumpList);
    connect(history, &QAbstractItemModel::rowsRemoved, this, &Application::updateJumpList);
    connect(history, &QAbstractItemModel::dataChanged, this, &Application::updateJumpList);
    updateJumpList();
    auto *session = new MediaSession(window);
    const auto updateTrack = [this, session] {
        // an empty track, which takes Windows' media overlay and the taskbar's buttons away
        if (m_covered) return session->setTrack({});
        const QString item = m_playlist.currentItemName();
        const QString show = m_playlist.currentShowName();
        const bool single = show.isEmpty() || LocalMedia::onThisPc(m_playlist.currentItemLink());
        if (single) session->setTrack(item.simplified());
        else session->setTrack(show.simplified(), item == show ? QString() : item.simplified());
    };
    connect(&m_playlist, &Playlist::currentItemChanged, session, updateTrack, Qt::QueuedConnection);
    connect(this, &Application::coveredChanged, session, updateTrack);
    if (auto *player = MpvPlayer::instance()) {
        const auto tellDiscord = [this, player] {
            using Playback = DiscordPresence::Playback;
            m_discordPresence.setPlayback(m_covered ? Playback::Stopped
                                          : player->state() == MpvPlayer::Playing ? Playback::Playing
                                          : player->state() == MpvPlayer::Paused ? Playback::Paused
                                                                                 : Playback::Stopped);
        };
        connect(player, &MpvPlayer::mpvStateChanged, &m_discordPresence, tellDiscord);
        connect(this, &Application::coveredChanged, &m_discordPresence, tellDiscord);
        tellDiscord();
        // a pause or a stop sends the place; while it plays, the periodic sync does
        connect(player, &MpvPlayer::mpvStateChanged, &m_mangayomi, [this, player] {
            if (player->state() == MpvPlayer::Stopped || (player->state() == MpvPlayer::Paused && !player->buffering()))
                m_mangayomi.requestSync();
        });
        connect(player, &MpvPlayer::mpvStateChanged, session, [session, player] {
            session->setPlaying(player->state() == MpvPlayer::Playing);
        }, Qt::QueuedConnection);
        connect(player, &MpvPlayer::timeChanged, session, [session, player] {
            session->setProgress(player->preciseTime(), player->preciseDuration());
        }, Qt::QueuedConnection);
    }
    connect(session, &MediaSession::suspending, this, [this] {
        m_playlist.hush();
        m_playlist.saveProgress();
    });
    connect(session, &MediaSession::screenSwitched, this, [this](bool on) {
        if (std::exchange(m_screenOn, on) != on) emit screenOnChanged();
    });
    connect(session, &MediaSession::previousRequested, this, [this] { m_playlist.stepItem(-1); });
    connect(session, &MediaSession::nextRequested, this, [this] { m_playlist.stepItem(1); });
    connect(session, &MediaSession::playPauseRequested, this, [this] {
        if (auto *player = MpvPlayer::instance(); player && !m_playlist.resumeStopped()) player->togglePlayPause();
    });
    QTimer::singleShot(0, session, updateTrack);
}

void Application::openArgument(const QString &argument) {
    if (argument.startsWith(kResumeArgument)) {
        const QString link = QUrl::fromPercentEncoding(argument.mid(kResumeArgument.size()).toUtf8());
        resumeFromHistory(link.isEmpty() ? m_library.historyModel()->linkAt(0) : link);
        return;
    }
    m_playlist.openUrl(QUrl::fromUserInput(argument), true);
}

void Application::setOpenWith(bool on) {
    Platform::setOpenWith(LocalMedia::playableExtensions(), on);
    emit openWithChanged();
}

void Application::updateJumpList() {
    const HistoryModel *history = m_library.historyModel();
    QList<Platform::JumpItem> items;
    for (int row = 0; row < std::min(history->rowCount(), 6); ++row) {
        const QModelIndex index = history->index(row);
        items.append({index.data(HistoryModel::Title).toString(),
                      kResumeArgument + QString::fromLatin1(QUrl::toPercentEncoding(index.data(HistoryModel::Link).toString()))});
    }
    if (items == m_jumpList) return;
    m_jumpList = items;
    QList<Platform::JumpItem> tasks;
    if (!items.isEmpty()) tasks.append({tr("Continue watching"), kResumeArgument});
    Platform::setJumpList(tasks, tr("Recently watched"), items);
}

// the site's filters for the mode and the app's own share; a key no group has (uploader) passes
static std::pair<QVariantMap, LocalFilter> splitFilters(const QVariantMap &filters, const QVariantList &groups,
                                                        const QString &mode) {
    const auto applies = [&mode](const QVariant &to) {
        return to.typeId() == QMetaType::Bool ? to.toBool() : to.toStringList().contains(mode);
    };
    QVariantMap set;
    LocalFilter local;
    for (auto it = filters.cbegin(); it != filters.cend(); ++it) {
        const QString value = it.value().toString();
        if (value.isEmpty()) continue;
        const auto found = std::find_if(groups.cbegin(), groups.cend(), [&it](const QVariant &group) {
            return group.toMap().value(QStringLiteral("key")).toString() == it.key();
        });
        const QVariantMap group = found == groups.cend() ? QVariantMap() : found->toMap();
        if (group.contains(QStringLiteral("sorts")) && !applies(group.value(QStringLiteral("sorts")))) continue;
        // a group for another group's choice counts only while that choice is picked
        const QVariantMap when = group.value(QStringLiteral("when")).toMap();
        if (std::any_of(when.keyBegin(), when.keyEnd(), [&](const QString &key) {
                return filters.value(key).toString() != when.value(key).toString();
            }))
            continue;
        // the site never sees a filter the app applies, so a change to one keeps the pages read
        if (!applies(group.value(QStringLiteral("local")))) {
            set.insert(it.key(), value);
            continue;
        }
        if (it.key() == QLatin1String("views")) {
            local.minViews = value.toLongLong();
        } else if (it.key() == QLatin1String("date")) {
            std::tie(local.from, local.to) = Provider::timeRange(value);
        } else if (it.key() == QLatin1String("duration")) {
            // seconds, "600-1800" or an open "3600-"
            local.minSeconds = value.section(QLatin1Char('-'), 0, 0).toInt();
            local.maxSeconds = value.section(QLatin1Char('-'), 1, 1).toInt();
        }
    }
    return {set, local};
}

void Application::search(const QString &query, const QVariantMap &filters) {
    auto *provider = m_providers.currentProvider();
    if (!provider) return;
    m_providers.retryFilterOptions();
    const int type = m_providers.currentTypeIndex();
    const auto [set, local] = splitFilters(filters, m_providers.filterGroups(), QStringLiteral("search"));
    if (provider->filtersSearch(type))
        m_results.browse({query, type, {}, set}, provider, local);
    else
        m_results.search(query, provider, local);
}

void Application::browse(const QString &sort, const QVariantMap &filters) {
    auto *provider = m_providers.currentProvider();
    if (!provider) return;
    m_providers.retryFilterOptions();
    if (!sort.isEmpty()) m_providers.setSort(sort);
    const QString mode = m_providers.sort();
    const auto [set, local] = splitFilters(filters, m_providers.filterGroups(), mode);
    m_results.browse({QString(), m_providers.currentTypeIndex(), mode, set}, provider, local);
}

void Application::loadResult(SearchResults &src, int index) {
    ShowData show = src.resultAt(index);
    if (show.provider && show.provider->playsDirectly(show.link)) {
        append(show, true);
        return;
    }
    m_show.setShow(show, watchOf(show.link));
}

void Application::append(const ShowData &show, bool play) {
    if (!show.provider) return;
    ShowData::WatchState watch = m_library.savedEntry(show.link).watchState();
    QSharedPointer<PlaylistItem> cached;
    if (m_show.show().link == show.link)
        cached = m_show.playlist();
    m_playlist.appendShow(show, cached, watch, play);
}

void Application::openEntry(const LibraryEntry &entry, bool autoResume, bool fromStart) {
    if (m_show.show().link == entry.link && m_show.isLoaded()) {
        m_playlist.dropAwaited();
        reopenShow(!autoResume);
        if (autoResume) continueWatching(fromStart);
        return;
    }

    auto *provider = m_providers.byName(entry.provider);
    if (!provider) {
        reportMissingProvider(entry.provider, entry.title);
        return;
    }
    ShowData::WatchState watch = entry.watchState();
    watch.playlist = m_playlist.find(entry.link);
    m_resumeFromStart = fromStart;
    if (autoResume) m_playlist.awaitShow(entry.show(provider));
    else m_playlist.dropAwaited();
    m_show.setShow(entry.show(provider), watch, !autoResume);
}

ShowData::WatchState Application::watchOf(const QString &link) const {
    ShowData::WatchState watch = m_library.savedEntry(link).watchState();
    watch.playlist = m_playlist.find(link);
    return watch;
}

ShowData::WatchState Application::relink(const QString &asked, const QString &link) {
    m_library.relink(asked, link);
    m_playlist.relinkAwaited(asked, link);
    return watchOf(link);
}

void Application::reloadShow() {
    if (m_show.show().link.isEmpty() || !m_show.show().provider) return;
    // a failed load has nothing to reload, so it is tried again
    if (!m_show.failure().isEmpty()) return m_show.retry();
    const int count = m_show.episodeCount();
    if (!m_show.reload(watchOf(m_show.link()))) return;
    m_checkedLink = m_show.link();
    m_checkedCount = count;
}

void Application::reopenShow(bool navigate) {
    if (!m_show.show().provider) {
        if (navigate) MainWindow::instance().navigateTo(MainWindow::Page::Details);
        return;
    }
    m_show.setShow(m_show.show(), watchOf(m_show.link()), navigate);
}

void Application::loadShow(int index, bool fromLibrary) {
    m_playlist.dropAwaited();
    if (!fromLibrary) { loadResult(m_results, index); return; }

    auto entry = m_library.entryAt(index);
    if (!entry.valid) return;
    openEntry(entry, false);
}

QString Application::showUrl(int index, bool fromLibrary) const {
    if (!fromLibrary) {
        const ShowData show = index == -1 ? m_show.show() : m_results.resultAt(index);
        if (!show.siteUrl.isEmpty()) return show.siteUrl;
        return show.provider ? show.provider->showUrl(show.link) : QString();
    }
    const LibraryEntry entry = m_library.entryAt(index);
    return siteUrl(entry.link, entry.provider);
}

QString Application::siteUrl(const QString &link, const QString &providerName) const {
    const Provider *provider = m_providers.byName(providerName);
    return provider && !link.isEmpty() ? provider->showUrl(link) : QString();
}

void Application::resumeFromHistory(const QString &link, bool fromStart) {
    const LibraryEntry entry = m_library.savedEntry(link);
    if (!entry.valid) {
        MainWindow::instance().reportInfo(tr("That show is no longer in History."));
        return;
    }
    if (entry.provider.isEmpty()) {
        // no provider means a folder, or a pasted link whose list lasts only while the app runs
        if (!QDir::isAbsolutePath(link)) {
            MainWindow::instance().reportInfo(tr("Pasted links are not kept. Paste the link again."));
            return;
        }
        m_playlist.openUrl(QUrl::fromLocalFile(link), !fromStart);
        // a folder holding only season folders has its first episode a level or more down
        for (auto list = fromStart ? m_playlist.find(link) : nullptr; list && !list->isEmpty(); list = list->at(0)) {
            int row = 0;
            while (row < list->count() && list->at(row)->isList()) ++row;
            if (row < list->count()) {
                m_playlist.playShowNow(list, row);
                break;
            }
        }
        return;
    }
    if (auto *provider = m_providers.byName(entry.provider); provider && provider->playsDirectly(link)) {
        m_playlist.appendShow(entry.show(provider), m_playlist.find(link), entry.watchState(), true);
        return;
    }
    openEntry(entry, true, fromStart);
}

// of the very episode Resume would play, as one further on would skip some
QString Application::downloadToResume(const QString &link, bool fromStart) const {
    const LibraryEntry entry = m_library.savedEntry(link);
    const bool onward = !fromStart && entry.lastWatchedIndex >= 0 && entry.progress >= Settings::instance().watchedFraction();
    const int row = fromStart ? 0 : qMax(entry.lastWatchedIndex, 0) + (onward ? 1 : 0);
    // extras may lie between the two, which only the site's list would tell
    const double number = fromStart ? 1 : onward && entry.placeNumber > 0 ? entry.placeNumber + 1 : -1;
    const auto numbered = [&](const DownloadQueue::Kept &kept) {
        return kept.episodeIndex > row && number > 0 && qFuzzyCompare(double(kept.episodeNumber), number)
            && (fromStart ? kept.season <= 1 : kept.season == entry.placeSeason);
    };
    const auto files = m_downloads.keptOf(link);
    QString found;
    for (const auto &[path, kept] : files.asKeyValueRange()) {
        if (!onward && !fromStart && !entry.lastWatchedLink.isEmpty() && kept.episodeLink == entry.lastWatchedLink) return path;
        if (kept.extra) continue;
        if (kept.episodeIndex == row) return path;
        if (numbered(kept)) found = path;
    }
    return found;
}

void Application::queueFromHistory(const QString &link) {
    const LibraryEntry entry = m_library.savedEntry(link);
    auto *provider = m_providers.byName(entry.provider);
    if (!entry.valid || !provider) return;
    QSharedPointer<PlaylistItem> cached;
    if (m_show.show().link == link)
        cached = m_show.playlist();
    m_playlist.appendShow(entry.show(provider), cached, entry.watchState(), false);
}

void Application::downloadResume(const QString &link, bool fromStart) {
    withLists({link}, [this, fromStart](const QList<ShowData> &shows) {
        for (const ShowData &show : shows) {
            const auto list = show.playlist();
            const int row = fromStart ? list->stepRow(-1, 1) : list->resumeIndex(Settings::instance().watchedFraction());
            m_downloads.downloadShow(show, QList<int>{qMax(row, 0)});
        }
    });
}

QVariantMap Application::addToLibrary(int index, int libraryType) {
    return addShow(index == -1 ? m_show.show() : m_results.resultAt(index), libraryType);
}

QVariantMap Application::addCardToLibrary(const QString &link, const QString &providerName, const QString &title,
                                          const QString &cover, int libraryType) {
    return addShow(cardShow(link, providerName, title, cover), libraryType);
}

QVariantMap Application::addShow(const ShowData &show, int libraryType) {
    const int oldType = m_library.libraryTypeOf(show.link);
    if (oldType == libraryType) return {};
    QVariantList rows;
    if (oldType >= 0) {
        rows = m_library.changeLibraryType(show.link, libraryType);
        if (rows.isEmpty()) return {};
    } else if (!m_library.add(show, libraryType)) {
        return {};
    }
    return {{"title", show.title}, {"link", show.link}, {"rows", rows}};
}

void Application::searchOnProvider(const QString &providerName, const QString &query) {
    Provider *provider = m_providers.byName(providerName);
    if (!provider) {
        MainWindow::instance().reportError(tr("%1 is not available.").arg(providerName), tr("Migrate"));
        return;
    }
    m_migrateSearch.search(query, provider);
}

void Application::openShowInfo(const QString &link, const QString &providerName, const QString &title,
                               const QString &cover) {
    if (link.isEmpty()) return;
    if (m_show.show().link == link) {
        reopenShow(true);
        return;
    }
    const ShowData show = cardShow(link, providerName, title, cover);
    if (!show.provider) { reportMissingProvider(providerName, title); return; }
    m_playlist.dropAwaited();
    m_show.setShow(show, watchOf(link));
}

ShowData Application::cardShow(const QString &link, const QString &providerName, const QString &title, const QString &cover) const {
    const LibraryEntry entry = m_library.savedEntry(link);
    return {title, link, entry.cover.isEmpty() ? cover : entry.cover, m_providers.byName(providerName), {}, entry.showType};
}

void Application::queueCard(const QString &link, const QString &providerName, const QString &title, const QString &cover, bool play) {
    // a folder or a file; a pasted link leads nowhere by itself
    if (providerName.isEmpty()) {
        if (QDir::isAbsolutePath(link)) m_playlist.openDropped({QUrl::fromLocalFile(link)}, play);
        else MainWindow::instance().reportInfo(tr("Pasted links are not kept. Paste the link again."));
        return;
    }
    const ShowData show = cardShow(link, providerName, title, cover);
    if (show.provider) append(show, play);
    else reportMissingProvider(providerName, title);
}

void Application::migrateShow(const QString &oldLink, int resultIndex, int resumeEpisode) {
    const auto oldEntry = m_library.entryForLink(oldLink);
    if (!oldEntry.valid) { MainWindow::instance().reportError(tr("That show is no longer in the library."), tr("Migrate")); return; }
    if (resultIndex < 0 || resultIndex >= m_migrateSearch.count()) {
        MainWindow::instance().reportError(tr("Pick a show first."), tr("Migrate")); return;
    }
    ShowData newShow = m_migrateSearch.resultAt(resultIndex);
    if (!newShow.provider) { MainWindow::instance().reportError(tr("That result has no provider."), tr("Migrate")); return; }

    if (newShow.link != oldLink && m_library.linkExists(newShow.link)) {
        MainWindow::instance().reportError(tr("That show is already in your library."), tr("Migrate"));
        return;
    }

    if (m_migrateFuture.isRunning()) {
        MainWindow::instance().reportError(tr("A migration is already running."), tr("Migrate"));
        return;
    }

    Provider *provider = newShow.provider;
    const bool keepProgress = oldEntry.placeNumber >= 0 ? int(oldEntry.placeNumber) == resumeEpisode
                                                        : oldEntry.lastWatchedIndex + 1 == resumeEpisode;
    // the air date or part tells the place apart from its issue's other parts
    qint64 placeAired = 0;
    QString placeName;
    auto oldList = m_playlist.find(oldLink);
    if (!oldList && m_show.show().link == oldLink) oldList = m_show.show().playlist();
    if (keepProgress && oldList) {
        if (const auto place = oldList->at(oldEntry.watchState().lastWatchedRow(*oldList))) {
            placeName = place->name;
            if (place->titled) placeAired = place->airedAt;
        }
    }

    MainWindow::instance().reportInfo(tr("Migrating to %1…").arg(provider->name()));
    m_migrateFuture = QtConcurrent::run([this, newShow, oldLink, resumeEpisode, provider, keepProgress, placeAired,
                                         placeName, oldTotal = oldEntry.totalEpisodes, cancel = m_closing]() mutable {
        Client client(cancel);
        try {
            provider->loadPlaylist(&client, newShow);
        } catch (const std::exception &e) {
            MainWindow::instance().reportError(
                tr("Could not load the show on that provider:\n%1").arg(QString::fromUtf8(e.what())), tr("Migrate"));
            return;
        } catch (...) {
            MainWindow::instance().reportError(
                tr("Could not load the show on that provider:\n%1").arg(tr("Unknown error.")), tr("Migrate"));
            return;
        }
        if (cancel.isCancelled()) return;

        auto playlist = newShow.playlist();
        // most sites answer an empty list rather than throw, and moving onto one would lose the place
        if (!playlist || playlist->isEmpty()) {
            const QString failure = client.lastError();
            MainWindow::instance().reportError(
                failure.isEmpty() ? tr("%1 has no episodes for %2.").arg(provider->name(), newShow.title)
                                  : tr("Could not load the show on that provider:\n%1").arg(failure),
                tr("Migrate"));
            return;
        }
        const int total = playlist->episodeCount();
        const int targetIndex = playlist->matchingRow(resumeEpisode, placeAired, placeName);
        const QString title = newShow.title, cover = newShow.coverUrl, newLink = newShow.link;
        const QString provName = provider->name();
        const int showType = newShow.type;
        QMetaObject::invokeMethod(this, [=, this]() {
            if (!m_library.entryForLink(oldLink).valid) {
                MainWindow::instance().reportError(tr("That show is no longer in the library."), tr("Migrate"));
                return;
            }
            // stopped first, so its progress and time are saved under the link that moves
            if (m_playlist.isPlaying(oldLink)) m_playlist.stop();
            bool ok = m_library.migrate(oldLink, newLink, title, cover, provName, showType,
                                        targetIndex, total, keepProgress, playlist.data());
            if (!ok) {
                MainWindow::instance().reportError(tr("Could not migrate. The show may already be in the library."), tr("Migrate"));
                return;
            }
            const PlaylistItem::Count count = playlist->counted();
            m_links.moved({newLink, title, count.first, count.last, count.starts, {}});
            m_downloads.followShow(oldLink, newShow, oldTotal);
            // the delays fit the old site's streams
            TrackPrefs prefs = TrackPrefs::parse(Choices::instance().of(oldLink, Choice::Tracks).toString());
            prefs.delays.clear();
            prefs.audioDelay = 0;
            Choices::instance().move(oldLink, newLink, prefs.toString());
            m_keepsakes.moveFrame(oldLink, newLink);

            auto migrated = newShow.playlist();
            if (migrated) migrated->setCurrentIndex(targetIndex);
            m_playlist.rekey(oldLink, migrated);
            if (newLink != oldLink && m_show.show().link == oldLink) {
                ShowData::WatchState watch = m_library.entryForLink(newLink).watchState();
                watch.playlist = migrated;
                m_show.setShow(newShow, watch, MainWindow::instance().page() == MainWindow::Page::Details);
            } else if (newLink != oldLink && migrated) {
                // a queued copy's marks need its list to name their episodes, as Details gives it
                m_library.restoreEpisodeProgress(migrated);
            }
            MainWindow::instance().reportDone(tr("Migrated to %1.").arg(provName));
        }, Qt::QueuedConnection);
    });
}

void Application::playFromEpisodeList(int index, bool append) {
    auto playlist = m_show.playlist();
    if (!playlist) return;
    if (!playlist->isValidIndex(index)) return;

    if (append) {
        // what plays goes on with its own next episode
        if (m_playlist.isPlaying(playlist->link)) return;
        const auto episode = playlist->at(index);
        const bool already = m_playlist.find(playlist->link) && playlist->queued == episode;
        playlist->queued = episode;
        m_playlist.append(playlist);
        emit m_playlist.queued(episode->displayName.simplified(), already);
    } else {
        m_playlist.playShowNow(playlist, index);
    }
}

void Application::copyToClipboard(const QString &text, bool notify) {
    QGuiApplication::clipboard()->setText(text);
    if (notify) MainWindow::instance().reportDone(tr("Copied to the clipboard."));
}

QString Application::episodeUrl(int index) const {
    const auto playlist = m_show.playlist();
    const auto episode = playlist ? playlist->at(index) : nullptr;
    return episode && m_show.provider() ? m_show.provider()->episodeUrl(*episode) : QString();
}

// a season with a page of its own says in its title which one it is
static Tracker::Place placeIn(const QString &title, const PlaylistItem::Count &count, const PlaylistItem &item) {
    const int named = count.starts.isEmpty() ? TrackerList::seasonIn(title) : 0;
    return {count.of(item), named > 0 ? named : item.season, int(item.lastNumber())};
}

static QVariantMap toldAs(double number, const QString &link, int row) {
    return {{"episode", int(number)}, {"episodeLink", link}, {"episodeRow", row}};
}

// with its place among all seasons, since the list may be gone by the time trackers hear of it
QVariantMap Application::told(const PlaylistItem &list, int row) const {
    const auto item = list.at(row);
    if (!item) return {};
    const Tracker::Place place = placeIn(titleOf(list.link), list.counted(), *item);
    QVariantMap told = toldAs(item->lastNumber(), item->link, row);
    told.insert({{"through", place.through}, {"season", place.season}});
    return told;
}

QVariantMap Application::placeEpisode(const PlaylistItem &list) const {
    const auto place = list.at(list.placeIndex());
    return place && place->progress() >= Settings::instance().watchedFraction() ? told(list, place->row()) : QVariantMap{};
}

QString Application::titleOf(const QString &link) const {
    return m_show.link() == link ? m_show.title() : m_library.savedEntry(link).title;
}

QVariantMap Application::markRows(const QSharedPointer<PlaylistItem> &list, int first, int last, bool watched) {
    QVariantList marks;
    for (const auto &item : list->children()) marks << item->mark();
    QVariantMap was{{"link", list->link}, {"marks", marks}, {"row", list->placeIndex()}, {"place", m_library.placeOf(list->link)}};
    QMap<double, QVariantList> rows;
    for (const QVariant &row : CurrentShow::mark(*list, first, last, watched)) rows[list->at(row.toInt())->mark()] << row;
    for (auto it = rows.cbegin(); it != rows.cend(); ++it) m_library.markEpisodes(list->link, it.value(), it.key());
    m_show.emitPlace(*list);
    if (list == m_show.playlist()) m_show.onPlaybackIndexChanged();
    if (watched) was.insert(placeEpisode(*list));
    return was;
}

// list is the show's own where it is open
QVariantMap Application::markCounted(const Playlist::Counted &counted, const QSharedPointer<PlaylistItem> &list, bool watched, bool ofShow) {
    QVariantMap was;
    if (list && list->provider()) {
        was = markRows(list, counted.row, counted.row, watched);
    } else {
        const double before = m_library.storedMark(counted.link, counted.episodeLink, counted.row);
        was = {{"link", counted.link}, {"first", counted.row}, {"place", m_library.placeOf(counted.link)}};
        if (list) was.insert(QStringLiteral("row"), list->placeIndex());
        if (m_library.markOne(counted.link, counted.row, counted.extra, watched,
                              ofShow && m_playlist.countedAs(m_playlist.episodeAt({})).link != counted.link))
            was.insert(QStringLiteral("marks"), QVariantList{before});
    }
    if (watched && ofShow && !counted.extra) {
        const QVariantMap mine = list ? told(*list, counted.row) : toldAs(counted.number, counted.episodeLink, counted.row);
        const auto at = [](const QVariantMap &one) { return one.value(QStringLiteral("through"), one.value(QStringLiteral("episode"), -1)).toInt(); };
        if (at(mine) > at(was)) was.insert(mine);
    }
    return was;
}

// named, as the key may have hit another episode than the one meant
static QString markedAs(float number, bool watched) {
    return (watched ? Application::tr("Marked episode %1 as watched.") : Application::tr("Marked episode %1 as unwatched.")).arg(number);
}

void Application::markDownload(const QString &path, bool watched) {
    const DownloadQueue::Kept kept = m_downloads.keptFor(path);
    if (!kept.valid || kept.episodeIndex < 0) return;
    QVariantMap was = markCounted({path, kept.showLink, kept.episodeLink, kept.episodeIndex, kept.episodeNumber, kept.extra},
                                  m_library.openList(kept.showLink), watched, true);
    was.insert(QStringLiteral("onDisk"), path);
    m_undoableFiles.insert(path);
    if (!watched) m_watchedFiles.remove(path);
    m_downloads.list()->rebuild();
    if (!kept.extra && kept.episodeNumber > -1) was.insert(QStringLiteral("said"), markedAs(kept.episodeNumber, watched));
    emit pickedWatched(1, {was}, watched);
}

void Application::toggleWatched(const QModelIndex &index) {
    const auto item = m_playlist.episodeAt(index);
    const auto own = item ? item->parent() : nullptr;
    if (!own || item->preview) return;
    const bool watched = !item->markedWatched && !own->isWatched(item->row(), own->placeIndex(), Settings::instance().watchedFraction());
    const Playlist::Counted counted = m_playlist.countedAs(item);
    const auto plays = m_playlist.episodeAt({});
    const bool ofShow = own->provider() || counted.link != own->link;
    // a folder's list, so that its marks find it
    if (own->isLocalDir()) m_library.restoreEpisodeProgress(own);
    const double fileMark = item->mark();
    QVariantMap was = markCounted(counted, own->provider() ? own : m_library.openList(counted.link), watched, ofShow);
    if (!own->provider()) {
        was.insert({{"folder", own->link}, {"file", item->link}, {"fileMark", fileMark}});
        // the place alone would still count one before it
        m_playlist.markFile(own->link, item->link, watched ? 1 : !item->extra && item->row() < own->placeIndex() ? -1 : 0);
    }
    if (const QString file = item == plays ? m_playlist.currentFile() : own->isLocalDir() ? item->link : QString(); !file.isEmpty()) {
        was.insert(QStringLiteral("onDisk"), file);
        m_undoableFiles.insert(file);
        if (!watched) m_watchedFiles.remove(file);
    }
    if (!item->titled && !item->extra && item->number > -1) was.insert(QStringLiteral("said"), markedAs(item->number, watched));
    emit pickedWatched(1, {was}, watched);
}

void Application::keepWatched(const QVariantList &before) {
    for (const QVariant &value : before) {
        const QVariantMap was = value.toMap();
        pushMarked(was.value(QStringLiteral("link")).toString(), was);
        if (const QString file = was.value(QStringLiteral("onDisk")).toString(); m_undoableFiles.remove(file)) dropWatched(file);
    }
}

TrackerLinks::Show Application::trackedShow(const QString &link) const {
    TrackerLinks::Show show{link};
    const LibraryEntry entry = m_library.savedEntry(link);
    show.title = titleOf(link);
    const int type = m_show.link() == link ? m_show.show().type : 0;
    show.film = (type ? type : m_library.showType(link)) == ShowData::Movie;
    auto list = m_library.openList(link);
    if (!list && m_show.link() == link) list = m_show.playlist();
    if (list && !list->provider()) return {link};
    if (!list) {
        if (entry.placeNumber > 0) show.watched = {int(entry.placeNumber), 0, int(entry.placeNumber)};
        return show;
    }
    const PlaylistItem::Count count = list->counted();
    show.first = count.first;
    show.last = count.last;
    show.starts = count.starts;
    const double watched = Settings::instance().watchedFraction();
    for (int row = list->placeIndex(), place = row; row >= 0; --row)
        if (const auto item = list->at(row); count.of(*item) > 0 && list->isWatched(row, place, watched)) {
            show.watched = placeIn(show.title, count, *item);
            break;
        }
    return show;
}

// only the open list can say so
bool Application::isUnmarked(const QString &link, int through) const {
    const auto list = m_library.openList(link);
    if (!list) return false;
    const PlaylistItem::Count count = list->counted();
    const double watched = Settings::instance().watchedFraction();
    for (int row = 0; row < list->count(); ++row)
        if (count.of(*list->at(row)) == through) return !list->isWatched(row, list->placeIndex(), watched);
    return false;
}

void Application::pushWatched(const QString &showLink, int number, const QString &episodeLink) {
    const auto push = [=, this](const QSharedPointer<PlaylistItem> &list) {
        const auto item = list ? list->at(list->indexOf(episodeLink)) : nullptr;
        if (!item) return false;
        m_links.push(showLink, placeIn(titleOf(showLink), list->counted(), *item));
        return true;
    };
    if (push(m_library.openList(showLink))) return;
    // a later season's number says nothing without the ones before it
    if (m_library.downloadedSeason(showLink, episodeLink) < 2) m_links.push(showLink, {number, 0, number});
    else withLists({showLink}, [=, this](const QList<ShowData> &shows) {
        if (!shows.isEmpty() && push(shows.first().playlist())) return;
        for (const QString &service : m_trackers.authenticatedNames())
            if (m_links.entry(showLink, service).value("valid").toBool())
                m_library.notifyTrackerFailure(service, showLink, number, tr("Could not load “%1”.").arg(titleOf(showLink)));
    }, true);
}

QVariantMap Application::markedEpisode(const QString &showLink) {
    auto list = m_show.playlist();
    if (!list || list->link != showLink) list = m_playlist.find(showLink);
    return list ? placeEpisode(*list) : QVariantMap{};
}

// apart from episodeMarked, so a mark with Undo pushes only once Undo has passed unused
void Application::pushMarked(const QString &showLink, const QVariantMap &marked) {
    const int episode = marked.value(QStringLiteral("episode"), -1).toInt();
    if (episode < 0) return;
    const double watched = Settings::instance().watchedFraction();
    const QString link = marked.value(QStringLiteral("episodeLink")).toString();
    const auto list = m_library.openList(showLink);
    const bool stands = list ? list->isWatched(list->indexOf(link), list->placeIndex(), watched)
                             : m_library.episodeProgress(showLink, link, marked.value(QStringLiteral("episodeRow")).toInt()) >= watched
                                   || m_playlist.fileMark(marked.value(QStringLiteral("folder")).toString(),
                                                          marked.value(QStringLiteral("file")).toString()) >= watched;
    if (!stands) return;
    if (const int through = marked.value(QStringLiteral("through")).toInt(); through > 0)
        m_links.push(showLink, {through, marked.value(QStringLiteral("season")).toInt(), episode});
    else
        pushWatched(showLink, episode, link);
}

void Application::continueWatching(bool fromStart) {
    const auto list = m_show.playlist();
    playFromEpisodeList(qMax(fromStart && list ? list->stepRow(-1, 1) : m_show.continueIndex(), 0), false);
}

void Application::withLists(const QStringList &links, const std::function<void(const QList<ShowData> &)> &then, bool quiet) {
    QList<ShowData> shows;
    QStringList asked, missed;
    for (const QString &link : links) {
        const LibraryEntry entry = m_library.savedEntry(link);
        Provider *provider = m_providers.byName(entry.provider);
        if (!provider) {
            missed << entry.title;
            continue;
        }
        shows << entry.show(provider);
        shows.last().setPlaylist(m_library.openList(link));
        asked << link;
    }
    const auto finish = [this, then, asked, quiet](QList<ShowData> shows, QStringList missed) {
        QList<ShowData> came;
        for (qsizetype i = 0; i < shows.size(); ++i) {
            ShowData &show = shows[i];
            if (show.link != asked[i]) relink(asked[i], show.link);
            if (const auto open = m_library.openList(show.link)) show.setPlaylist(open);
            const auto list = show.playlist();
            if (!list || list->isEmpty()) {
                missed << show.title;
                continue;
            }
            if (!m_library.openList(show.link)) {
                m_library.restoreEpisodeProgress(list);
                const int place = m_library.savedEntry(show.link).watchState().lastWatchedRow(*list);
                place < 0 ? list->keepNoPlace() : list->keepPlace(place);
                list->setCurrentIndex(place);
            }
            came << show;
        }
        then(came);
        if (!missed.isEmpty() && !quiet)
            MainWindow::instance().reportWarning(missed.size() == 1 ? tr("Could not load “%1”.").arg(missed.first())
                                                 : tr("Could not load %1 shows: %2").arg(missed.size()).arg(missed.join(QStringLiteral(", "))),
                                                 tr("Library"));
    };
    if (std::ranges::all_of(shows, [](const ShowData &show) { return !show.playlist().isNull(); })) return finish(shows, missed);
    if (!quiet) MainWindow::instance().reportInfo(tr("Loading…"));
    m_listRuns.add(QtConcurrent::run([this, shows, missed, finish, cancel = m_closing]() mutable {
        QThreadPool few;
        few.setMaxThreadCount(4);
        QtConcurrent::blockingMap(&few, shows, [&cancel](ShowData &show) {
            if (show.playlist() || cancel.isCancelled()) return;
            try {
                Client client(cancel, false);
                show.provider->loadPlaylist(&client, show);
            } catch (const std::exception &error) {
                logWarn() << "Library" << "could not load" << show.title << error.what();
            }
        });
        if (cancel.isCancelled()) return;
        QMetaObject::invokeMethod(this, [shows, missed, finish] { finish(shows, missed); }, Qt::QueuedConnection);
    }));
}

static QList<int> unwatchedRows(const PlaylistItem &list, bool extras) {
    const double watched = Settings::instance().watchedFraction();
    const int place = list.placeIndex();
    QList<int> rows;
    for (int i = 0; i < list.count(); ++i)
        if (const auto item = list.at(i); !item->preview && (extras || !item->extra) && !list.isWatched(i, place, watched)) rows << i;
    return rows;
}

void Application::markWatched(const QStringList &links) {
    withLists(links, [this](const QList<ShowData> &shows) {
        if (shows.isEmpty()) return;
        int episodes = 0;
        QVariantList before;
        for (const ShowData &show : shows) {
            const auto list = show.playlist();
            const qsizetype left = unwatchedRows(*list, Settings::instance().showExtras()).size();
            if (left == 0) continue;
            episodes += int(left);
            before << markRows(list, 0, -1, true);
        }
        emit pickedWatched(episodes, before, true);
    });
}

void Application::undoWatched(const QVariantList &before) {
    for (const QVariant &value : before) {
        const QVariantMap was = value.toMap();
        const QString link = was.value(QStringLiteral("link")).toString();
        const QVariantList marks = was.value(QStringLiteral("marks")).toList();
        if (const auto list = m_library.openList(link); list && was.contains(QStringLiteral("row"))) {
            const int row = was.value(QStringLiteral("row")).toInt();
            row < 0 ? list->keepNoPlace() : list->keepPlace(row);
        }
        QMap<double, QVariantList> rows;
        const int first = was.value(QStringLiteral("first")).toInt();
        for (int i = 0; i < marks.size(); ++i) rows[marks[i].toDouble()] << first + i;
        for (auto it = rows.cbegin(); it != rows.cend(); ++it) m_library.markEpisodes(link, it.value(), it.key());
        m_library.restorePlace(link, was.value(QStringLiteral("place")).toMap());
        m_library.rereadLists({link});
        // after the reread from the store, which also sets a folder's list
        if (was.contains(QStringLiteral("file")))
            m_playlist.markFile(was.value(QStringLiteral("folder")).toString(), was.value(QStringLiteral("file")).toString(),
                                was.value(QStringLiteral("fileMark")).toDouble());
        const QString onDisk = was.value(QStringLiteral("onDisk")).toString();
        m_undoableFiles.remove(onDisk);
        m_watchedFiles.remove(onDisk);
        if (!onDisk.isEmpty()) m_downloads.list()->rebuild();
    }
}

void Application::downloadUnwatched(const QStringList &links) {
    withLists(links, [this](const QList<ShowData> &shows) {
        bool any = shows.isEmpty();
        for (const ShowData &show : shows) {
            const QList<int> rows = unwatchedRows(*show.playlist(), false);
            any = any || !rows.isEmpty();
            m_downloads.downloadShow(show, rows);
        }
        if (!any) MainWindow::instance().reportInfo(tr("All watched"));
    });
}

void Application::downloadCurrentShow(int startIndex, int endIndex, int maxHeight) {
    if (endIndex < 0) endIndex = startIndex;
    m_downloads.downloadShow(m_show.show(), startIndex, endIndex, maxHeight);
}

void Application::downloadEpisodes(const QList<int> &rows, int maxHeight) {
    m_downloads.downloadShow(m_show.show(), rows, maxHeight);
}

int Application::episodeDownloadState(int index) const {
    const auto playlist = m_show.playlist();
    const auto episode = playlist ? playlist->at(index) : nullptr;
    return episode ? m_downloads.episodeState(m_show.show().title, m_show.show().link, *episode)
                   : DownloadQueue::NotDownloaded;
}

int Application::rowDownloadState(const QModelIndex &index) const {
    const auto episode = index.isValid() ? m_playlist.episodeAt(index) : nullptr;
    const auto list = episode ? episode->parent() : nullptr;
    return list && list->provider() ? m_downloads.episodeState(list->name, list->link, *episode) : -1;
}

void Application::downloadRow(const QModelIndex &index) {
    const auto episode = index.isValid() ? m_playlist.episodeAt(index) : nullptr;
    const auto list = episode ? episode->parent() : nullptr;
    if (!list || !list->provider()) return;
    ShowData show(list->name, list->link, m_library.savedEntry(list->link).cover, list->provider());
    show.setPlaylist(list);
    m_downloads.downloadShow(show, QList<int>{episode->row()});
}

QVariantMap Application::downloadCounts(const QList<int> &rows) const {
    const auto playlist = m_show.playlist();
    const QSet<int> picked(rows.cbegin(), rows.cend());
    int downloaded = 0, queued = 0, showQueued = 0;
    QHash<QString, QSet<QString>> listings;
    for (int row = 0; playlist && row < playlist->count(); ++row) {
        const bool counts = picked.contains(row);
        const auto state = m_downloads.episodeState(m_show.show().title, m_show.show().link, *playlist->at(row),
                                                    &listings);
        showQueued += state == DownloadQueue::Queued;
        downloaded += counts && state == DownloadQueue::Downloaded;
        queued += counts && state == DownloadQueue::Queued;
    }
    return {{"downloaded", downloaded}, {"queued", queued}, {"showQueued", showQueued}};
}

QVariantMap Application::downloadsUnderWay() const {
    QVariantMap rows;
    const auto playlist = m_show.playlist();
    for (int i = 0; playlist && i < m_downloads.count(); ++i) {
        const DownloadTask *task = m_downloads.taskAt(i);
        if (task->leaving || task->origin.showLink != playlist->link) continue;
        if (const int row = playlist->indexOf(task->origin.episodeLink); row >= 0)
            rows.insert(QString::number(row), QVariantMap{{"state", task->status()}, {"progress", task->progressValue() / 100.0}});
    }
    return rows;
}

void Application::appendToPlaylists(int index, bool fromLibrary, bool play) {
    if (!fromLibrary) { append(m_results.resultAt(index), play); return; }

    auto entry = m_library.entryAt(index);
    if (!entry.valid) return;
    auto *provider = m_providers.byName(entry.provider);
    if (!provider) {
        reportMissingProvider(entry.provider, entry.title);
        return;
    }

    QSharedPointer<PlaylistItem> cached;
    if (m_show.show().link == entry.link)
        cached = m_show.playlist();

    m_playlist.appendShow(entry.show(provider), cached, entry.watchState(), play);
}
