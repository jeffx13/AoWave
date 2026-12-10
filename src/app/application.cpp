#include "app/application.h"
#include "app/hans.h"
#include <QDir>
#include <QFutureWatcher>
#include "media/playlist/ytdlp.h"
#include "library/trackers/tracker.h"
#include <QFile>
#include <QFontDatabase>
#include <QFontMetricsF>
#include <QtEndian>
#include <QQuickStyle>
#include <QVersionNumber>
#include <QtConcurrent/QtConcurrentRun>
#include <QThreadPool>
#include <QQuickItem>
#include <QQuickWindow>
#include <QTimer>
#include <QClipboard>
#include <QGuiApplication>
#include <QFileInfo>
#include <QProcess>
#include <QDirIterator>
#include <QLocale>
#include <QRegularExpression>
#include <libxml/parser.h>
#include "app/async.h"
#include "app/logger.h"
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

Application::Application(const QString &launchPath)
    : m_explorer(this)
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

    xmlInitParser();
    new HlsProxy(this);
    DanmakuAss::pruneCache(Settings::tempDir() + QStringLiteral("/danmaku"));
    DanmakuAss::pruneCache(Settings::tempDir() + QStringLiteral("/subtitles"), 0);
    DanmakuAss::pruneCache(Settings::tempDir() + QStringLiteral("/downloadsubs"));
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

    m_trackers.setTrackers({ new Trakt, new AniList, new Mal });
    Log::mark("app-trackers");
    connect(&m_library, &Library::newEpisodesFound, this, &Application::announceNewEpisodes);
    // sound ends with the window; the player itself shuts down after the saves, which still read it
    connect(qApp, &QCoreApplication::aboutToQuit, this, [] {
        if (MpvPlayer *player = MpvPlayer::instance()) player->pause();
    });
    connect(qApp, &QCoreApplication::aboutToQuit, &m_mangayomi, &MangayomiSync::flush);
    connect(qGuiApp, &QGuiApplication::applicationStateChanged, &m_mangayomi, [this](Qt::ApplicationState state) {
        if (state == Qt::ApplicationActive) m_mangayomi.syncIfStale();
    });
    connect(&m_mangayomi, &MangayomiSync::pairFinished, this, [](bool ok, const QString &message) {
        if (ok) MainWindow::instance().reportInfo(message, tr("Mangayomi sync"));
        else MainWindow::instance().reportWarning(message, tr("Mangayomi sync"));
    });
    connect(&m_mangayomi, &MangayomiSync::listUpdated, this, [this](const QString &link) {
        m_playlist.refreshList(link);
        if (m_show.show().link == link) m_show.onPlaybackIndexChanged();
    });
    // a list open or queued here follows unless it plays; queued, so a list that opened at the old place
    // takes the new one after
    connect(&m_mangayomi, &MangayomiSync::placeMoved, this, [this](const QString &link, int row) {
        const auto list = m_library.openList(link);
        // not a move the pull's write rolled back, or one a later move replaced
        if (!list || !list->isValidIndex(row) || m_playlist.isPlaying(link)
            || m_library.savedEntry(link).lastWatchedIndex != row)
            return;
        list->setCurrentIndex(row);
        if (m_show.show().link == link) m_show.onPlaybackIndexChanged();
    }, Qt::QueuedConnection);
    connect(&m_providers, &ProviderList::sitesChecked, this, [this](const QStringList &failed) {
        if (failed.isEmpty()) return;
        m_library.addNotification(QStringLiteral("provider"), tr("%1 did not respond.").arg(failed.join(QStringLiteral(", "))),
                                  tr("Run a test search in Settings > Providers."), QString());
    });
    connect(&m_downloads, &DownloadQueue::downloadFinished, this, [this](const QString &path, const QString &title) {
        m_library.addNotification(QStringLiteral("download"), title, tr("Downloaded"), path);
    });
    connect(&m_downloads, &DownloadQueue::trashed, &m_library, &Library::forgetLocalProgress);

    connect(&m_playlist, &Playlist::episodeCompleted, this, &Application::pushWatched);
    const auto storeLink = [this](const QString &tracker, const QString &showLink, const QVariantMap &entry,
                                  const QString &via = {}) {
        m_library.setTrackerLink(showLink, tracker, entry.value("remoteId").toString(),
                                 entry.value("status").toString(), entry.value("score").toDouble(),
                                 entry.value("progress").toInt(), via);
    };
    connect(&m_trackers, &TrackerList::entryLoaded, this,
            [this, storeLink](const QString &tracker, const QString &showLink, const QVariantMap &entry) {
                const QString mal = QStringLiteral("MyAnimeList"), malId = entry.value("malId").toString();
                // a link taken from AniList's idMal follows AniList until one is picked by hand
                const bool fromAniList = tracker == mal
                                         && m_malFromAniList.take(showLink) == entry.value("remoteId").toString();
                if (!entry.value("valid").toBool()) return;
                storeLink(tracker, showLink, entry, fromAniList ? QStringLiteral("AniList") : QString());
                const Tracker *malTracker = TrackerList::byName(mal);
                if (tracker == QLatin1String("AniList") && malTracker && malTracker->isAuthenticated()
                    && m_library.takesIdMal(showLink, malId)) {
                    m_malFromAniList.insert(showLink, malId);
                    m_trackers.link(mal, showLink, malId);
                }
            });
    connect(&m_trackers, &TrackerList::pushFinished, this,
            [this, storeLink](const QString &tracker, const QString &showLink, bool ok, const QString &error,
                        const QVariantMap &entry, bool automatic) {
                // unlinked or linked elsewhere while it ran
                if (m_library.trackerLink(showLink, tracker).value("remoteId") != entry.value("remoteId")) return;
                if (ok) {
                    storeLink(tracker, showLink, entry);
                } else if (automatic) {
                    // nobody asked for this push just now, so only the bell hears of it
                    m_library.notifyTrackerFailure(tracker, showLink, entry.value("progress").toInt(), error);
                }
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
        [this](const QString &showLink, int index) { return m_library.episodePlayedAt(showLink, index); },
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
        m_playlist.mergeEpisodes(list, fresh);
    });

    m_playlist.setDownloadLookup([this](const QString &showLink, const QString &episodeLink) {
        return m_downloads.downloadedFile(showLink, episodeLink);
    });
    m_playlist.setKeptLookup([this](const QString &path) {
        const DownloadQueue::Kept kept = m_downloads.keptFor(path);
        return Playlist::KeptEpisode{kept.valid, kept.showLink, kept.provider, kept.showTitle, kept.cover,
                                     kept.episodeLink, kept.episodeIndex, kept.episodeNumber, kept.extra};
    });
    m_playlist.setLocalResumeLookup([this](const QString &folder) {
        return m_library.localFolderProgress(folder);
    });
    connect(&m_playlist, &Playlist::localProgressUpdated,
            &m_library,  &Library::updateLocalProgress);
    connect(&m_playlist, &Playlist::localProgressStale,
            &m_library,  &Library::forgetLocalProgress);

    if (launchPath.startsWith(kResumeArgument))
        QTimer::singleShot(0, this, [this, launchPath] { openArgument(launchPath); });
    else if (!launchPath.isEmpty())
        m_playlist.openUrl(QUrl::fromUserInput(launchPath), false);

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
                // a one-part video's row is its list
                if (item && item->solo && item->count() > 0) item = item->at(qMax(0, item->currentIndex())).data();
                m_skipTimes.onCurrentItemChanged(item);
                m_discordPresence.onCurrentItemChanged(item);
                m_show.onPlaybackIndexChanged();
            });

    connect(&m_library, &Library::fetchedAllEpCounts,
            &m_libraryProxyModel, &LibraryProxyModel::refreshFilter);

    // a check whose load failed or was cancelled ends here: its showChanged, queued first, never came
    connect(&m_show, &CurrentShow::isLoadingChanged, this, [this] { if (!m_show.isLoading()) m_checkedLink.clear(); });
    // Continue and the watched counts read the threshold when worked out
    connect(&Settings::instance(), &Settings::watchedPercentChanged, &m_show, &CurrentShow::onPlaybackIndexChanged);
    connect(&m_show, &CurrentShow::showChanged, this, [this]() {
        const ShowData &show = m_show.show();
        m_library.updateShowCover(show.link, show.coverUrl);
        m_library.updateShowTitle(show.link, show.title);
        m_library.updateShowType(show.link, show.type);
        auto playlist = m_show.playlist();
        m_library.restoreEpisodeProgress(playlist);
        // Continue was worked out on the list as it loaded, before the marks of the rows past the place
        m_show.onPlaybackIndexChanged();
        m_library.cacheHistoryMeta(show.link, show.title, show.coverUrl,
                                   show.provider ? show.provider->name() : QString(),
                                   playlist ? playlist->episodeCount() : 0, show.type, show.ended());
        if (playlist) m_library.raiseEpisodeCount(show.link, playlist->episodeCount());
        if (const QString resume = std::exchange(m_autoResumeLink, {}); !resume.isEmpty() && resume == show.link)
            continueWatching(m_resumeFromStart);
        if (const QString checked = std::exchange(m_checkedLink, {}); !checked.isEmpty() && checked == show.link) {
            const int added = m_show.episodeCount() - m_checkedCount;
            MainWindow::instance().reportInfo(added <= 0 ? tr("No new episodes.")
                                              : added == 1 ? tr("1 new episode.") : tr("%1 new episodes.").arg(added),
                                              show.title);
        }
    });

    std::setlocale(LC_NUMERIC, "C");
    QQuickStyle::setStyle("Universal");

    connect(&m_explorer, &SearchResults::countChanged, this, [seen = false](int count) mutable {
        if (seen || count <= 0) return;
        seen = true;
        Log::mark("explore-first-results");
    });
    browse(QString());
    Log::mark("app-end");
}

bool Application::isNewerVersion(const QString &latest, const QString &current) {
    return QVersionNumber::fromString(latest).normalized() > QVersionNumber::fromString(current).normalized();
}

void Application::afterFirstFrame() {
    if (std::exchange(m_afterFirstFrameDone, true)) return;
    m_library.maintain();
    m_downloads.pruneMissing();
    QTimer::singleShot(5000, this, [this] {
        if (!Platform::quiet() && Settings::instance().get(Config::UpdateCheck)) checkForUpdates(false);
    });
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
    m_toolsFuture = QtConcurrent::run([this] {
        const auto firstLine = [](const QString &tool, const QString &argument) {
            QProcess process;
            process.setProcessChannelMode(QProcess::MergedChannels);
            process.start(Settings::toolPath(tool), {argument});
            if (!process.waitForFinished(5000)) process.kill();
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

namespace {
// covers, danmaku and subtitles come back by themselves; the rest is in use or slow to rebuild
const QStringList kClearableCaches{QStringLiteral("images"), QStringLiteral("danmaku"), QStringLiteral("subtitles")};
}

qint64 Application::sweepCache(const QString &dir, bool remove) {
    qint64 bytes = 0;
    for (const QString &name : kClearableCaches) {
        QDirIterator it(dir + QLatin1Char('/') + name, QDir::Files | QDir::Hidden | QDir::System, QDirIterator::Subdirectories);
        while (it.hasNext()) {
            const QFileInfo file = it.nextFileInfo();
            // a file in use stays, and is not counted as freed
            if (!remove || QFile::remove(file.filePath())) bytes += file.size();
        }
    }
    return bytes;
}

void Application::measureCache() {
    if (m_cacheFuture.isRunning()) return;
    m_cacheBytes = -1;
    emit cacheBytesChanged();
    m_cacheFuture = QtConcurrent::run([this] {
        const double bytes = double(sweepCache(Settings::tempDir(), false));
        QMetaObject::invokeMethod(this, [this, bytes] {
            m_cacheBytes = bytes;
            emit cacheBytesChanged();
        }, Qt::QueuedConnection);
    });
}

void Application::clearCache() {
    if (m_cacheFuture.isRunning()) return;
    m_cacheBytes = -1;
    emit cacheBytesChanged();
    m_cacheFuture = QtConcurrent::run([this] {
        const qint64 freed = sweepCache(Settings::tempDir(), true);
        const double left = double(sweepCache(Settings::tempDir(), false));
        QMetaObject::invokeMethod(this, [this, freed, left] {
            m_cacheBytes = left;
            emit cacheBytesChanged();
            MainWindow::instance().reportDone(tr("Freed %1.").arg(QLocale().formattedDataSize(freed)));
        }, Qt::QueuedConnection);
    });
}

void Application::checkForUpdates(bool manual) {
    if (m_updateChecking) return;
    m_updateChecking = true;
    emit updateCheckingChanged();
    m_updateCancel = CancelToken{};
    const CancelToken cancel = m_updateCancel;
    m_updateFuture = QtConcurrent::run([this, cancel, manual]() {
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

        // only this project's GitHub pages open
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
            else if (noRelease) window.reportInfo(tr("No release yet."), tr("Updates"));
            else if (newer) window.reportInfo(tr("Version %1 is available.").arg(latest), tr("Updates"));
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
    const auto finish = [this, process, done](bool ok) {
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
    // a stalled update would keep the buttons busy for good
    QTimer::singleShot(5 * 60 * 1000, process, [process] { process->kill(); });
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
        // About and the copied diagnostics name the version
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

Application::~Application() {
    m_updateCancel.cancel();
    m_migrateCancel.cancel();
    waitFor(m_updateFuture, "Application update check");
    waitFor(m_migrateFuture, "Application migrate");
    waitFor(m_toolsFuture, "Application tool versions");
    waitFor(m_cacheFuture, "Application cache");
    xmlCleanupParser();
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

// in memory, since the shipped font is someone else's; it sets these an em wide, the slash 0.6
QByteArray Application::narrowPunctuation(QByteArray font) {
    const qint64 size = font.size();
    const auto u16 = [&](qint64 at) -> int {
        return at >= 0 && at + 2 <= size ? qFromBigEndian<quint16>(font.constData() + at) : 0;
    };
    const auto u32 = [&](qint64 at) -> qint64 {
        return at >= 0 && at + 4 <= size ? qFromBigEndian<quint32>(font.constData() + at) : 0;
    };
    QHash<QByteArray, qint64> tables;
    for (qint64 entry = 12; entry < 12 + 16 * qint64(u16(4)) && entry + 16 <= size; entry += 16)
        tables.insert(font.mid(entry, 4), u32(entry + 8));
    const qint64 cmap = tables.value("cmap", -1), head = tables.value("head", -1), hmtx = tables.value("hmtx", -1),
                 loca = tables.value("loca", -1), glyf = tables.value("glyf", -1), hhea = tables.value("hhea", -1);
    if (cmap < 0 || head < 0 || hmtx < 0 || loca < 0 || glyf < 0 || hhea < 0) return font;

    const auto glyphOf = [&](int code) {
        for (int i = 0; i < u16(cmap + 2); ++i) {
            const qint64 table = cmap + u32(cmap + 8 + 8 * i);
            if (u16(table) != 4) continue;
            const int segments = u16(table + 6) / 2;
            const qint64 ends = table + 14, starts = ends + 2 * segments + 2, deltas = starts + 2 * segments,
                         ranges = deltas + 2 * segments;
            for (int s = 0; s < segments; ++s) {
                if (u16(ends + 2 * s) < code || u16(starts + 2 * s) > code) continue;
                const int range = u16(ranges + 2 * s);
                const int index = range ? u16(ranges + 2 * s + range + 2 * (code - u16(starts + 2 * s))) : code;
                return index ? (index + u16(deltas + 2 * s)) & 0xFFFF : 0;
            }
        }
        return 0;
    };
    const int em = u16(head + 18), side = em / 20;
    const bool longOffsets = u16(head + 50) != 0;
    const auto put16 = [&](qint64 to, int value) { qToBigEndian<quint16>(quint16(value), font.data() + to); };
    for (const int code : {0xB7, 0x2018, 0x2019, 0x201C, 0x201D, 0x2F}) {
        const int glyph = glyphOf(code);
        if (glyph <= 0 || glyph >= u16(hhea + 34) || hmtx + 4 * glyph + 4 > size || em <= 0) continue;
        const qint64 at = glyf + (longOffsets ? u32(loca + 4 * glyph) : 2 * qint64(u16(loca + 2 * glyph)));
        const qint64 end = glyf + (longOffsets ? u32(loca + 4 * glyph + 4) : 2 * qint64(u16(loca + 2 * glyph + 2)));
        const int contours = qint16(u16(at)), xMin = qint16(u16(at + 2)), xMax = qint16(u16(at + 6));
        // a glyph already narrowed, or with little to gain, stays
        if (end > size || end <= at + 12 || contours < 1 || xMax - xMin > em * 35 / 100
            || u16(hmtx + 4 * glyph) < xMax - xMin + 2 * side + em / 10)
            continue;

        // the first point's x is the only absolute one, so moving it moves the outline
        const qint64 flags = at + 12 + 2 * contours + u16(at + 10 + 2 * contours);
        qint64 xs = flags;
        for (int point = 0, points = u16(at + 10 + 2 * (contours - 1)) + 1; point < points && xs < end; ++point) {
            if ((uchar(font[xs++]) & 0x08) && xs < end) point += uchar(font[xs++]);
        }
        if (xs + 2 > end) continue;
        const int flag = uchar(font[flags]), shift = side - xMin;
        if (flag & 0x02) {
            // a one-byte x keeps its sign in the flag, so the moved one must keep it too
            const int x = (flag & 0x10 ? 1 : -1) * uchar(font[xs]) + shift;
            if ((flag & 0x10 ? x : -x) < 0 || qAbs(x) > 255) continue;
            font[xs] = char(qAbs(x));
        } else if (flag & 0x10) {
            continue;
        } else {
            put16(xs, qint16(u16(xs)) + shift);
        }
        put16(at + 2, xMin + shift);
        put16(at + 6, xMax + shift);
        put16(hmtx + 4 * glyph, xMax - xMin + 2 * side);
        put16(hmtx + 4 * glyph + 2, side);
    }
    return font;
}

// decided as the font loads, before QML reads it
bool Application::simplifiesChinese() const { return Hans::patched(); }

void Application::setFont(const QString &fontPath) {
    QFile file(fontPath);
    // a Traditional interface keeps its own characters, which then fall back to a system font
    const bool simplify = Settings::instance().uiLanguage() != QLatin1String("zh_TW");
    const int fontId = file.open(QIODevice::ReadOnly)
        ? QFontDatabase::addApplicationFontFromData(Hans::adopt(narrowPunctuation(file.readAll()), simplify)) : -1;
    auto families = QFontDatabase::applicationFontFamilies(fontId);
    const QString defaultFamily = fontId != -1 && !families.isEmpty() ? families.first() : QGuiApplication::font().family();
    const auto updateFont = [defaultFamily, current = std::make_shared<QString>()](bool live) {
        const QString chosen = Settings::instance().appFont();
        QFont font(chosen.isEmpty() ? defaultFamily : chosen);
        font.setPixelSize(20);
        const QString previous = std::exchange(*current, font.family());
        if (live && previous == font.family()) return;
        QGuiApplication::setFont(font);
        if (!live) return;
        for (QWindow *window : QGuiApplication::allWindows())
            if (auto *quick = qobject_cast<QQuickWindow *>(window))
                applyFontFamily(quick->contentItem(), previous, font.family());
    };
    connect(&Settings::instance(), &Settings::appFontChanged, this, [updateFont]() { updateFont(true); });
    updateFont(false);

    // first text loads the font engine (250 ms): do it on a worker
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

// a titled episode goes by its label; several at once are counted
static QString newEpisodesText(const QVariantMap &show) {
    const int added = show.value(QStringLiteral("added")).toInt();
    const QString label = show.value(QStringLiteral("label")).toString();
    return added > 1 ? Application::tr("%1 new episodes.").arg(added)
         : !label.isEmpty() ? Application::tr("%1 is out.").arg(label)
         : Application::tr("Episode %1 is out.").arg(show.value(QStringLiteral("total")).toInt());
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
        title = only.value(QStringLiteral("added")).toInt() > 1 ? first : tr("New episode of %1").arg(first);
        message = newEpisodesText(only);
    } else {
        QStringList names;
        for (const QVariant &show : shows.mid(0, 3)) names << show.toMap().value(QStringLiteral("title")).toString();
        title = tr("New episodes");
        message = shows.size() > 3 ? tr("%1 and %2 more").arg(names.join(QStringLiteral(", "))).arg(shows.size() - 3)
                                   : names.join(QStringLiteral(", "));
    }
    MainWindow::instance().reportInfo(message, title);
    if (!Settings::instance().episodeNotifications()) return;
    Platform::notify(title, message, [this] {
        MainWindow::instance().navigateTo(MainWindow::Library);
        if (!m_window) return;
        m_window->setWindowStates(m_window->windowStates() & ~Qt::WindowMinimized);
        m_window->show();
        m_window->raise();
        m_window->requestActivate();
    });
}

void Application::attachWindow(QWindow *window) {
    if (!window) return;
    m_window = window;
    if (auto *quick = qobject_cast<QQuickWindow *>(window)) {
        connect(quick, &QQuickWindow::frameSwapped, this, [this] {
            Log::mark("first-frame");
            QMetaObject::invokeMethod(this, [this] {
                afterFirstFrame();
                QTimer::singleShot(3000, qApp, [] { Log::mark("settled"); });
                if (const int seconds = qEnvironmentVariableIntValue("AOWAVE_EXIT_AFTER_STARTUP"); seconds > 0)
                    QTimer::singleShot(seconds * 1000, qApp, &QCoreApplication::quit);
            }, Qt::QueuedConnection);
        }, Qt::ConnectionType(Qt::DirectConnection | Qt::SingleShotConnection));
    }
    QTimer::singleShot(30000, this, &Application::afterFirstFrame);
    QTimer::singleShot(3000, this, [this] { applyJsRuntime(QStringLiteral("saved")); });
    QTimer::singleShot(30000, this, [this] { m_providers.checkSites(Platform::quiet()); });
    if (Platform::quiet()) return;
    HistoryModel *history = m_library.historyModel();
    connect(history, &QAbstractItemModel::modelReset, this, &Application::updateJumpList);
    connect(history, &QAbstractItemModel::rowsRemoved, this, &Application::updateJumpList);
    connect(history, &QAbstractItemModel::dataChanged, this, &Application::updateJumpList);
    updateJumpList();
    auto *session = new MediaSession(window);
    const auto updateTrack = [this, window, session] {
        const QString item = m_playlist.currentItemName();
        const QString show = m_playlist.currentShowName();
        window->setTitle(show.isEmpty() ? (item.isEmpty() ? QStringLiteral(APP_NAME) : item) : show);
        session->setTrack(item);
    };
    connect(&m_playlist, &Playlist::currentItemChanged, session, updateTrack, Qt::QueuedConnection);
    if (auto *player = MpvPlayer::instance()) {
        const auto tellDiscord = [this, player] {
            using Playback = DiscordPresence::Playback;
            m_discordPresence.setPlayback(player->state() == MpvPlayer::Playing ? Playback::Playing
                                          : player->state() == MpvPlayer::Paused ? Playback::Paused
                                                                                 : Playback::Stopped);
        };
        connect(player, &MpvPlayer::mpvStateChanged, &m_discordPresence, tellDiscord);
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
    connect(session, &MediaSession::previousRequested, this, [this] { m_playlist.stepItem(-1); });
    connect(session, &MediaSession::nextRequested, this, [this] { m_playlist.stepItem(1); });
    connect(session, &MediaSession::playPauseRequested, this, [] {
        if (auto *player = MpvPlayer::instance()) player->togglePlayPause();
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
    Platform::setOpenWith({"mp4", "mkv", "avi", "webm", "mov"}, on);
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

// the filters that apply to the mode (a sort or "search") and the share the app applies itself;
// a key no group has (uploader) passes as it is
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
    if (!set.isEmpty() && provider->filtersSearch(type))
        m_explorer.browse({query, type, {}, set}, provider, local);
    else
        m_explorer.search(query, type, provider, local);
}

void Application::browse(const QString &sort, const QVariantMap &filters) {
    auto *provider = m_providers.currentProvider();
    if (!provider) return;
    m_providers.retryFilterOptions();
    if (!sort.isEmpty()) m_providers.setSort(sort);
    const QString mode = m_providers.sort();
    const auto [set, local] = splitFilters(filters, m_providers.filterGroups(), mode);
    m_explorer.browse({QString(), m_providers.currentTypeIndex(), mode, set}, provider, local);
}

void Application::loadResult(SearchResults &src, int index) {
    ShowData show = src.resultAt(index);
    if (show.provider && show.provider->playsDirectly(show.link)) {
        appendResult(src, index, true);
        return;
    }
    ShowData::WatchState watch = m_library.savedEntry(show.link).watchState();
    watch.playlist = m_playlist.find(show.link);
    m_show.setShow(show, watch);
}

void Application::appendResult(SearchResults &src, int index, bool play) {
    auto show = src.resultAt(index);
    if (!show.provider) return;
    ShowData::WatchState watch = m_library.savedEntry(show.link).watchState();
    QSharedPointer<PlaylistItem> cached;
    if (m_show.show().link == show.link)
        cached = m_show.playlist();
    m_playlist.appendShow(show.title, show.link, show.provider, cached, watch, play, false, show.type);
}

void Application::openEntry(const LibraryEntry &entry, bool autoResume, bool fromStart) {
    if (m_show.show().link == entry.link) {
        m_autoResumeLink.clear();
        reopenShow(!autoResume);
        if (autoResume) continueWatching(fromStart);
        return;
    }

    auto *provider = m_providers.byName(entry.provider);
    if (!provider) {
        reportMissingProvider(entry.provider, entry.title);
        return;
    }
    ShowData show(entry.title, entry.link, entry.cover, provider, QString(), entry.showType);
    ShowData::WatchState watch = entry.watchState();
    watch.playlist = m_playlist.find(entry.link);
    m_autoResumeLink = autoResume ? entry.link : QString();
    m_resumeFromStart = fromStart;
    m_show.setShow(show, watch);
}

std::pair<ShowData, ShowData::WatchState> Application::currentShowAgain() const {
    const ShowData &current = m_show.show();
    ShowData::WatchState watch = m_library.savedEntry(current.link).watchState();
    watch.playlist = m_playlist.find(current.link);
    return {ShowData(current.title, current.link, current.coverUrl, current.provider, current.latestTxt, current.type),
            watch};
}

void Application::reloadShow() {
    if (m_show.show().link.isEmpty() || !m_show.show().provider) return;
    const int count = m_show.episodeCount();
    const auto [show, watch] = currentShowAgain();
    if (!m_show.reload(show, watch)) return;
    m_checkedLink = show.link;
    m_checkedCount = count;
}

void Application::reopenShow(bool navigate) {
    if (!m_show.show().provider) {
        if (navigate) MainWindow::instance().navigateTo(MainWindow::Page::Details);
        return;
    }
    const auto [show, watch] = currentShowAgain();
    m_show.setShow(show, watch, navigate);
}

void Application::loadShow(int index, bool fromLibrary) {
    m_autoResumeLink.clear();
    if (!fromLibrary) { loadResult(m_explorer, index); return; }

    auto entry = m_library.entryAt(index);
    if (!entry.valid) return;
    openEntry(entry, false);
}

QString Application::showUrl(int index, bool fromLibrary) const {
    if (!fromLibrary) {
        const ShowData show = index == -1 ? m_show.show() : m_explorer.resultAt(index);
        if (!show.siteUrl.isEmpty()) return show.siteUrl;
        return show.provider ? show.provider->showUrl(show.link) : QString();
    }
    const LibraryEntry entry = m_library.entryAt(index);
    const Provider *provider = entry.valid ? m_providers.byName(entry.provider) : nullptr;
    return provider ? provider->showUrl(entry.link) : QString();
}

// fromStart: a rewatch of a show watched to its end, from its first episode
void Application::resumeFromHistory(const QString &link, bool fromStart) {
    const LibraryEntry entry = m_library.savedEntry(link);
    if (!entry.valid) {
        MainWindow::instance().reportInfo(tr("That show is no longer in History."));
        return;
    }
    if (entry.provider.isEmpty()) {
        // a folder, which openUrl reports if it is gone; a pasted link's list lasts only while the app runs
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
        m_playlist.appendShow(entry.title, entry.link, provider, m_playlist.find(link), entry.watchState(), true, false,
                              entry.showType);
        return;
    }
    openEntry(entry, true, fromStart);
}

QVariantMap Application::addToLibrary(int index, int libraryType) {
    const auto show = (index == -1) ? m_show.show() : m_explorer.resultAt(index);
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
    m_migrateSearch.search(query, 0, provider);
}

void Application::openShowInfo(const QString &link, const QString &providerName, const QString &title,
                               const QString &cover) {
    if (link.isEmpty()) return;
    if (m_show.show().link == link) {
        reopenShow(true);
        return;
    }
    auto *provider = m_providers.byName(providerName);
    if (!provider) { reportMissingProvider(providerName, title); return; }
    const LibraryEntry entry = m_library.savedEntry(link);
    ShowData show(title, link, entry.valid ? entry.cover : cover, provider);
    ShowData::WatchState watch = entry.valid ? entry.watchState() : ShowData::WatchState{};
    watch.playlist = m_playlist.find(link);
    m_autoResumeLink.clear();
    m_show.setShow(show, watch);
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
    // another episode than the place's starts unwatched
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

    MainWindow::instance().reportInfo(tr("Migrating to %1…").arg(provider->name()), tr("Migrate"));
    m_migrateCancel = CancelToken{};
    m_migrateFuture = QtConcurrent::run([this, newShow, oldLink, resumeEpisode, provider, keepProgress, placeAired,
                                         placeName, cancel = m_migrateCancel]() mutable {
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
            // stopped first, so its progress and time are saved under the link that moves
            if (m_playlist.isPlaying(oldLink)) m_playlist.stop();
            bool ok = m_library.migrate(oldLink, newLink, title, cover, provName, showType,
                                        targetIndex, total, keepProgress);
            if (!ok) {
                MainWindow::instance().reportError(tr("Could not migrate. The show may already be in the library."), tr("Migrate"));
                return;
            }
            Settings &s = Settings::instance();
            const auto carry = [&s](const QString &from, const QString &to) {
                if (const QVariant value = s.value(from); !value.toString().isEmpty()) s.setValue(to, value);
            };
            carry(Config::skipProfile(oldLink), Config::skipProfile(newLink));
            carry(Config::skipMal(oldLink), Config::skipMal(newLink));
            carry(Config::skipQuery(oldLink), Config::skipQuery(newLink));
            carry(Config::linkKey("skipoff/", oldLink), Config::linkKey("skipoff/", newLink));
            // the delays fit the old site's streams
            if (const QString tracks = s.value(QStringLiteral("tracks/") + oldLink).toString(); !tracks.isEmpty()) {
                TrackPrefs prefs = TrackPrefs::parse(tracks);
                prefs.subDelay = prefs.audioDelay = 0;
                s.setValue(QStringLiteral("tracks/") + newLink, prefs.toString());
            }
            for (int i = 0; i < m_trackers.rowCount(); ++i) {
                const QString service = m_trackers.data(m_trackers.index(i), TrackerList::NameRole).toString();
                carry(Library::unlinkedKey(oldLink, service), Library::unlinkedKey(newLink, service));
            }

            auto migrated = newShow.playlist();
            if (migrated) migrated->setCurrentIndex(targetIndex);
            m_playlist.rekey(oldLink, migrated);
            if (newLink != oldLink && m_show.show().link == oldLink) {
                ShowData::WatchState watch = m_library.entryForLink(newLink).watchState();
                watch.playlist = migrated;
                m_show.setShow(newShow, watch, false);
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
        playlist->queued = playlist->at(index);
        m_playlist.append(playlist);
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

void Application::markPlaylistEpisode(const QModelIndex &index, bool watched) {
    auto *item = index.isValid() ? static_cast<PlaylistItem *>(index.internalPointer()) : nullptr;
    const auto list = item && !item->isList() ? item->parent() : nullptr;
    if (!list || !list->provider()) return;
    if (list == m_show.playlist()) {
        const QVariantList marked = m_show.markRange(item->row(), item->row(), watched);
        m_library.markEpisodes(list->link, marked, watched ? 1 : 0);
        if (!marked.isEmpty()) pushMarked(list->link, markedEpisode(list->link));
        return;
    }
    const QVariantList marked = CurrentShow::mark(*list, item->row(), item->row(), watched);
    m_library.markEpisodes(list->link, marked, watched ? 1 : 0);
    if (!marked.isEmpty()) {
        m_show.emitPlace(*list);
        pushMarked(list->link, markedEpisode(list->link));
    }
}

void Application::pushWatched(const QString &showLink, int episodeNumber) {
    m_trackers.autoPush(showLink, episodeNumber, [this](const QString &link, const QString &service) {
        return m_library.trackerLink(link, service);
    });
}

int Application::markedEpisode(const QString &showLink) {
    auto list = m_show.playlist();
    if (!list || list->link != showLink) list = m_playlist.find(showLink);
    const auto current = list ? list->at(list->placeIndex()) : nullptr;
    return current && current->progress() >= Settings::instance().watchedFraction() ? int(current->number) : -1;
}

// apart from episodeMarked, so a mark with Undo pushes once Undo has passed
void Application::pushMarked(const QString &showLink, int episode) {
    if (episode >= 0) pushWatched(showLink, episode);
}

// fromStart: a rewatch, from the first episode
void Application::continueWatching(bool fromStart) {
    const auto list = m_show.playlist();
    playFromEpisodeList(qMax(fromStart && list ? list->stepRow(-1, 1) : m_show.continueIndex(), 0), false);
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

void Application::appendToPlaylists(int index, bool fromLibrary, bool play) {
    if (!fromLibrary) { appendResult(m_explorer, index, play); return; }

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

    m_playlist.appendShow(entry.title, entry.link, provider, cached, entry.watchState(), play, false, entry.showType);
}
