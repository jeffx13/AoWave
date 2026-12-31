#include "library/downloads/downloadtask.h"
#include "library/downloads/downloadqueue.h"
#include <QDeadlineTimer>
#include <QDir>
#include <QDirIterator>
#include <QStorageInfo>
#include <QFileInfo>
#include <QLocale>
#include <QProcess>
#include <QThread>
#include <QDateTime>
#include <QRegularExpression>
#include "providers/showdata.h"
#include "providers/provider.h"
#include "providers/providerlist.h"
#include "app/logger.h"
#include "app/mainwindow.h"
#include "media/player/danmaku.h"
#include "media/player/subtitles.h"
#include "media/playlist/servers.h"
#include "app/settings.h"
#include "system/platform.h"
#include "app/exception.h"
#include "net/client.h"
#include "net/hlsproxy.h"
#include <QCryptographicHash>
#include <QSaveFile>
#include <cmath>

DownloadTask::DownloadTask(const QString &videoName, const QString &folder, const QString &link, const QString &displayName)
    : videoName(videoName), folder(folder), link(link), displayName(displayName)
{}

DownloadTask::DownloadTask(QSharedPointer<PlaylistItem> episode, Provider *provider, const QString &workDir)
    : m_episode(episode), m_provider(provider)
{
    if (episode && episode->parent()) {
        QString showName = episode->parent()->name;
        videoName = DownloadQueue::episodeFileName(*episode);
        displayName = episode->name == showName ? showName : showName + " : " + videoName;
        folder = workDir;

        origin = {provider ? provider->name() : QString(), episode->link, showName,
                  episode->number, episode->season, episode->parent()->link, QString(), episode->row(), episode->extra};
    }
}

QSharedPointer<DownloadTask> DownloadTask::restore(const QString &savedName, const QString &savedFolder,
                                                   const QString &savedLink, const QString &savedLabel,
                                                   const Origin &savedOrigin, bool keptPart) {
    if (savedName.isEmpty() || savedFolder.isEmpty()) return {};
    auto task = QSharedPointer<DownloadTask>::create(savedName, savedFolder, savedLink, savedLabel);
    task->origin = savedOrigin;
    Provider *provider = ProviderList::byName(savedOrigin.provider);
    if (provider && !savedOrigin.episodeLink.isEmpty()) {
        auto show = QSharedPointer<PlaylistItem>::create(savedOrigin.showName, provider, savedOrigin.episodeLink);
        show->emplaceBack(savedOrigin.episodeSeason, savedOrigin.episodeNumber, savedOrigin.episodeLink,
                          savedName);
        task->m_episode  = show->at(0);
        task->m_provider = provider;
        task->link.clear();
    }
    // a whole video whose move failed, or was not noted, in the container it was made in
    task->keepPart = keptPart;
    task->m_useMkv.store((keptPart && QFile::exists(task->basePath() + ".part.mkv")) || QFile::exists(task->basePath() + ".mkv"),
                         std::memory_order_release);
    task->m_status.store(Paused, std::memory_order_release);
    task->m_isPaused.store(true, std::memory_order_release);
    task->m_progressText = tr("Paused");
    return task;
}

static QString tool(const QString &name) {
    return DownloadTask::toolDir.isEmpty() ? Settings::toolPath(name) : DownloadTask::toolDir + QLatin1Char('/') + name;
}

QString DownloadTask::toolPath() { return tool(QStringLiteral("N_m3u8DL-RE.exe")); }

QString DownloadTask::ffmpegPath() { return tool(QStringLiteral("ffmpeg.exe")); }

bool DownloadTask::checkDependencies() {
    return QFile::exists(toolPath()) && QFile::exists(ffmpegPath());
}

int DownloadTask::piecesAtOnce() const {
    if (connections > 0) return connections;
    // a host of whole files may refuse an address that opens many connections, so a retry opens one
    if (!m_playlists.isEmpty()) return autoRetries > 0 ? 1 : 4;
    return qMax(2, QThread::idealThreadCount() / together);
}

QStringList DownloadTask::toolArguments() const {
    QStringList args {
        m_playlists.isEmpty() ? link : tmpDir() + QLatin1Char('/') + kPlaylist,
        "--save-dir", outDir(),
        "--tmp-dir", tmpDir(),
        "--save-name", videoName,
        "--ffmpeg-binary-path", ffmpegPath(),
        "--del-after-done", "--no-date-info", "--no-log",
        "--auto-select", "--no-ansi-color",
        "--ui-language", "en-US"
    };
    if (maxHeight > 0 && !uncapped)
        args << "--drop-video" << ("res=" + tallerThan(maxHeight));
    // the tool reads only K and M
    if (maxSpeed.endsWith(QLatin1Char('G'), Qt::CaseInsensitive))
        args << "--max-speed" << QString::number(maxSpeed.chopped(1).toDouble() * 1024) + QLatin1Char('M');
    else if (!maxSpeed.isEmpty())
        args << "--max-speed" << maxSpeed;
    // by itself the tool gives up on a piece that failed three times
    args << "--thread-count" << QString::number(piecesAtOnce()) << "--download-retry-count" << "10";
    if (!m_playlists.isEmpty()) args << "--binary-merge";
    for (auto it = headers.constBegin(); it != headers.constEnd(); ++it)
        args << "-H" << (it.key() + ": " + it.value());
    return args;
}

DownloadTask::Progress DownloadTask::parseProgress(const QByteArray &output, int atOnce) {
    // only video bars count, as the tool draws a bar per stream and a waiting audio reads 0%
    static const QRegularExpression barRegex(R"(Vid\b.*?(\d+)/(\d+)\s+(\d+\.\d+)%(.*?)(?:\d\d:\d\d:\d\d|--:--:--|\*\*:\*\*:\*\*))",
                                             QRegularExpression::DotMatchesEverythingOption);
    static const QRegularExpression speedRegex(R"(([\d.]+\s*[KMGTP]?i?B(?:ps|/s)))");
    static const QRegularExpression sizeRegex(R"(([\d.]+\s*[KMGTP]?i?B)\s*/\s*([\d.]+)\s*([KMGTP]?i?B)(?!ps|/s))");
    // N_m3u8DL-RE runs fields together, as in "698.81MB/701.04MB192.00KBps"
    static const QRegularExpression unitRegex(R"(([\d.])\s*([KMGTP]?i?B))");
    const auto readable = [](QString amount) {
        amount.replace(unitRegex, QStringLiteral("\\1 \\2"));
        if (amount.endsWith(QLatin1String("ps"))) { amount.chop(2); amount += QLatin1String("/s"); }
        return amount;
    };

    Progress progress;
    const QString text = QString::fromUtf8(output);
    QRegularExpressionMatch bar;
    for (auto it = barRegex.globalMatch(text); it.hasNext();) bar = it.next();
    if (!bar.hasMatch()) return progress;
    progress.percent = static_cast<int>(bar.captured(3).toFloat());
    const QString figures = bar.captured(4);
    if (const auto match = speedRegex.match(figures); match.hasMatch()) progress.speed = readable(match.captured(1));
    if (const auto match = sizeRegex.match(figures); match.hasMatch()) {
        progress.done = readable(match.captured(1));
        // the tool reckons it by whole pieces alone, so those under way make it several times too high
        if (const int whole = bar.captured(1).toInt(); whole >= atOnce) {
            const double underWay = qMin(atOnce, bar.captured(2).toInt() - whole) / 2.0;
            progress.total = QString::number(match.captured(2).toDouble() * whole / qMax(1.0, whole + underWay), 'f', 2)
                             + QLatin1Char(' ') + match.captured(3);
        }
    }
    return progress;
}

DownloadTask::ToolReport DownloadTask::readToolOutput(const QByteArray &output, const QString &host) {
    QString text = QString::fromUtf8(output);
    text.remove(QChar(0x2501));
    static const QRegularExpression head(QStringLiteral(R"((\d{2}:\d{2}:\d{2})\.\d{3} (INFO|WARN|ERROR|DEBUG)\s*:\s*)"));
    static const QRegularExpression bar(QStringLiteral(R"((?:Vid|Aud|Sub)\b.*?\d+/\d+\s+[\d.]+%.*$)"));
    static const QRegularExpression lineEnd(QStringLiteral("[\r\n]"));
    static const QStringList routine{QStringLiteral("Writing meta json"), QStringLiteral("Reading media info")};
    struct Message { QString time, level, text; };
    QList<Message> messages;
    QList<QRegularExpressionMatch> heads;
    for (auto it = head.globalMatch(text); it.hasNext();) heads << it.next();
    for (qsizetype i = 0; i < heads.size(); ++i) {
        const QString level = heads[i].captured(2);
        if (level == QLatin1String("INFO") || level == QLatin1String("DEBUG")) continue;
        const qsizetype end = i + 1 < heads.size() ? heads[i + 1].capturedStart() : text.size();
        QString body = text.mid(heads[i].capturedEnd(), end - heads[i].capturedEnd());
        body = body.left(body.indexOf(lineEnd)).remove(bar).trimmed();
        if (std::none_of(routine.cbegin(), routine.cend(), [&body](const QString &r) { return body.startsWith(r); }))
            messages.append({heads[i].captured(1), level, body});
    }

    ToolReport report;
    bool errors = false;
    int total = 0, downloaded = 0, refused = 0, dropped = 0, slow = 0;
    QString lastError;
    static const QRegularExpression count(QStringLiteral(R"(total:\s*(\d+),\s*downloaded:\s*(\d+))"));
    static const QRegularExpression status(QStringLiteral(R"(does not indicate success:\s*(\d{3}))"));
    for (const Message &message : std::as_const(messages)) {
        if (message.level == QLatin1String("ERROR")) {
            errors = true;
            if (const auto match = count.match(message.text); match.hasMatch()) {
                total = match.captured(1).toInt();
                downloaded = match.captured(2).toInt();
            } else if (message.text.compare(QLatin1String("Failed"), Qt::CaseInsensitive) != 0) {
                lastError = message.text;
            }
        } else if (const auto match = status.match(message.text); match.hasMatch()) {
            refused = match.captured(1).toInt();
        } else if (message.text.contains(QLatin1String("ended prematurely"))) {
            ++dropped;
        } else if (message.text.contains(QLatin1String("too slow")) || message.text.contains(QLatin1String("Timeout"))) {
            ++slow;
        }
    }
    report.failed = total > downloaded;
    if (report.failed) {
        const QString cause = refused == 403 ? tr("%1 refused them (HTTP 403)").arg(host)
                            : refused == 404 ? tr("%1 did not have them (HTTP 404)").arg(host)
                            : refused > 0    ? tr("%1 answered HTTP %2").arg(host).arg(refused)
                            : dropped > 0    ? tr("the connection to %1 dropped").arg(host)
                            : slow > 0       ? tr("%1 was too slow").arg(host)
                                             : QString();
        report.reason = cause.isEmpty() ? tr("%1 of %2 parts did not download.").arg(total - downloaded).arg(total)
                                        : tr("%1 of %2 parts did not download: %3.").arg(total - downloaded).arg(total).arg(cause);
    } else if (errors) {
        while (lastError.endsWith(QLatin1Char('.'))) lastError.chop(1);
        report.reason = lastError.isEmpty() ? tr("The download tool stopped.")
                                            : tr("The download tool stopped: %1.").arg(lastError);
    }
    // the tool crashes on anything but a playlist, a web page say
    if (!report.failed && text.contains(QLatin1String("Input not supported"))) report.reason = tr("%1 did not send a video.").arg(host);

    QStringList lines;
    int repeats = 0;
    for (qsizetype i = 0; i < messages.size(); ++i) {
        if (i + 1 < messages.size() && messages[i + 1].level == messages[i].level && messages[i + 1].text == messages[i].text) {
            ++repeats;
            continue;
        }
        QString line = QStringLiteral("%1 %2: %3").arg(messages[i].time, messages[i].level, messages[i].text);
        if (repeats > 0) line += QStringLiteral(" (×%1)").arg(repeats + 1);
        lines << line;
        repeats = 0;
    }
    report.detail = lines.mid(qMax<qsizetype>(0, lines.size() - 15)).join(QLatin1Char('\n'));
    return report;
}

QString DownloadTask::tallerThan(int height) {
    const QString digits = QString::number(height);
    QStringList taller{QStringLiteral("[0-9]{%1,}").arg(digits.size() + 1)};
    for (qsizetype i = 0; i < digits.size(); ++i) {
        const int digit = digits[i].digitValue();
        if (digit < 9)
            taller << digits.left(i) + QStringLiteral("[%1-9][0-9]{%2}").arg(digit + 1).arg(digits.size() - i - 1);
    }
    return QStringLiteral("x(%1)$").arg(taller.join(QLatin1Char('|')));
}

static QStringList subtitleOptions(const QList<DownloadTask::SubtitleFile> &subtitles, const QString &danmakuXml) {
    QStringList args;
    for (int i = 0; i < subtitles.size(); ++i) {
        const DownloadTask::SubtitleFile &sub = subtitles[i];
        const bool styled = sub.path.endsWith(".ass", Qt::CaseInsensitive)
                         || sub.path.endsWith(".ssa", Qt::CaseInsensitive);
        args << QStringLiteral("-c:s:%1").arg(i) << (styled ? "copy" : "srt");
        if (!sub.lang.isEmpty())
            args << QStringLiteral("-metadata:s:s:%1").arg(i) << ("language=" + sub.lang);
        if (!sub.name.isEmpty())
            args << QStringLiteral("-metadata:s:s:%1").arg(i) << ("title=" + sub.name);
    }
    if (!danmakuXml.isEmpty())
        args << "-attach" << QDir::toNativeSeparators(danmakuXml)
             << "-metadata:s:t:0" << "mimetype=application/xml" << "-metadata:s:t:0" << "filename=danmaku.xml";
    return args;
}

// providers throw, and an exception escaping a runnable is terminate
QString DownloadTask::extractLink() {
    extractError.clear();
    try {
        return extractLinkInner();
    } catch (AppException &e) {
        e.log("Downloads");
        extractError = e.message();
    } catch (const std::exception &e) {
        logWarn() << "Downloads" << displayName << e.what();
        extractError = QString::fromUtf8(e.what());
    } catch (...) {
        logWarn() << "Downloads" << displayName << "unknown extraction error";
    }
    return {};
}

// the parts in .tmp fit only the stream they came from
static ServerSelector::Result tryServer(Client &client, Provider *provider, const QList<VideoServer> &servers,
                                        const QString &name, int maxHeight, ServerSelector::Playability *seen) {
    ServerSelector::Result result;
    for (qsizetype i = 0; i < servers.size(); ++i) {
        if (servers[i].name != name) continue;
        *seen = ServerSelector::Playability::Unknown;
        try {
            Source source = provider->extractSource(&client, servers[i]);
            source.keepTrustedTracks();
            if (!client.isCancelled()) *seen = ServerSelector::bestPlayable(&client, source, maxHeight, name, ServerSelector::Background);
            if (*seen == ServerSelector::Playability::Playable) {
                result.index = int(i);
                result.source = std::move(source);
            }
        } catch (AppException &e) {
            e.log("Downloads");
        } catch (const std::exception &e) {
            logWarn() << "Downloads" << name << e.what();
        }
        break;
    }
    return result;
}

QString DownloadTask::extractLinkInner() {
    if (!m_provider || !m_episode || m_cancel.isCancelled())
        return {};

    setProgressText(tr("Extracting source…"));
    Client client(m_cancel);

    auto servers = m_provider->loadServers(&client, m_episode.data());
    if (m_cancel.isCancelled()) return {};

    // a restart forgets the source, so the one the parts came from is kept beside them
    if (QFile source(sourceFile()); m_server.isEmpty() && source.open(QIODevice::ReadOnly)) {
        m_server = QString::fromUtf8(source.readLine()).trimmed();
        m_height = source.readLine().trimmed().toInt();
    }
    ServerSelector::Result res;
    auto seen = ServerSelector::Playability::Broken;
    if (!m_server.isEmpty()) res = tryServer(client, m_provider, servers, m_server, maxHeight, &seen);
    // another server discards the parts, so an unanswering server gets the retries first
    if (!res.found() && seen == ServerSelector::Playability::Unknown && autoRetries < kAutoRetries
        && QFileInfo::exists(tmpDir())) {
        extractError = tr("%1 did not respond.").arg(m_server);
        return {};
    }
    if (!res.found() && !m_cancel.isCancelled())
        res = ServerSelector::findWorkingServer(&client, m_provider, servers, ServerSelector::Background, maxHeight);
    if (!res.found() || m_cancel.isCancelled()) return {};

    // the selector put the best within the cap first
    const auto &videos = res.source.videos;
    qsizetype pick = 0;
    const QString server = servers[res.index].name;
    if (server == m_server && m_height > 0) {
        for (qsizetype i = 0; i < videos.size(); ++i)
            if (videos[i].height == m_height) { pick = i; break; }
    }
    // anything but a web address would reach the tool as one of its options or protocols
    const auto refused = [this](const QUrl &url) {
        if (url.scheme() == QLatin1String("http") || url.scheme() == QLatin1String("https")) return false;
        logWarn() << "Downloads" << displayName << "refused a link that is not http(s):" << url.scheme();
        return true;
    };
    if (refused(videos[pick].url)) return {};
    if (const QList<Track> &audios = res.source.audios;
        !audios.isEmpty() && !audios.first().url.isEmpty() && refused(audios.first().url))
        return {};
    const int height = videos[pick].height;
    if (!m_server.isEmpty() && (server != m_server || height != m_height)) {
        logInfo() << "Downloads" << displayName << "now comes from" << server << height << "instead of" << m_server << m_height;
        m_partsStale = true;
        // subtitles fit their own server's video, but old ones stay where the new one has none
        if (server != m_server && !res.source.subtitles.isEmpty()) discardSubtitles();
    }
    m_server = server;
    m_height = height;
    const QString shown = height > 0 ? QStringLiteral("%1p · %2").arg(height).arg(server) : server;
    QMetaObject::invokeMethod(this, [this, shown] { m_sourceText = shown; }, Qt::AutoConnection);
    m_refreshPrimaryVideoUrl = pick == 0 ? std::move(res.source.refreshPrimaryVideoUrl) : nullptr;
    link = videos[pick].url.toString();
    videoTitle = videos[pick].title;
    audioLink.clear();
    audioTitle.clear();
    if (!res.source.audios.isEmpty()) {
        audioLink  = res.source.audios.first().url.toString();
        audioTitle = res.source.audios.first().title;
    }
    headers = res.source.headers;
    audioLang = res.source.audioLang;
    if (audioLang.isEmpty() && audioLink.isEmpty() && videos[pick].url.path().endsWith(QLatin1String(".m3u8"), Qt::CaseInsensitive)) {
        static const QRegularExpression start(QStringLiteral(
            R"re(#EXT-X-MEDIA:(?=[^\n]*TYPE=AUDIO)(?=[^\n]*DEFAULT=YES)[^\n]*LANGUAGE="([^"]+)")re"));
        audioLang = start.match(client.get(link, headers).body).captured(1);
    }
    connections = res.source.connections;
    piecesPerSecond = res.source.piecesPerSecond;

    if (subtitleFiles.isEmpty() && !(res.source.subtitles.isEmpty() && addedSubtitles.isEmpty())) {
        setProgressText(tr("Fetching subtitles…"));
        fetchSubtitles(client, res.source.subtitles);
    }
    fetchDanmaku(res.source);
    setProgressText(tr("Source found"));
    return link;
}

// a playlist of the file's byte ranges; empty for what the tool reads by itself
static std::optional<QByteArray> rangesOf(Client &client, const QString &link, QMap<QString, QString> headers, qint64 &size) {
    constexpr qint64 kPieceBytes = 4 << 20;
    const QUrl url(link);
    if (url.path().endsWith(QLatin1String(".m3u8"), Qt::CaseInsensitive)) return QByteArray();
    headers.insert(QStringLiteral("Range"), QStringLiteral("bytes=0-1023"));
    const auto answer = client.getBytes(link, headers);
    if (answer.code != 200 && answer.code != 206) return std::nullopt;
    if (!answer.bytes.contains('\0')) return QByteArray();
    if (answer.code == 206) size = answer.header("Content-Range").section(QLatin1Char('/'), 1).toLongLong();
    if (size <= 0 && answer.bytes.startsWith('\x47')) return QByteArray();
    QByteArray list = "#EXTM3U\n##" + QByteArray::number(size) + "\n#EXT-X-TARGETDURATION:1\n";
    qint64 at = 0;
    do {
        list += "#EXTINF:1,\n";
        if (size > 0) list += "#EXT-X-BYTERANGE:" + QByteArray::number(qMin(kPieceBytes, size - at)) + '@' + QByteArray::number(at) + '\n';
        list += url.toEncoded() + '\n';
    } while ((at += kPieceBytes) < size);
    return list + "#EXT-X-ENDLIST\n";
}

// the tool takes one playlist and crashes on a video in one file
bool DownloadTask::makePlaylists() {
    m_playlists.clear();
    Client client(m_cancel);
    client.setBypassEnabled(false).setMaxBodyBytes(1024);
    qint64 videoBytes = 0, soundBytes = 0;
    m_bytes = 0;
    const auto video = rangesOf(client, link, headers, videoBytes);
    const auto sound = video && !audioLink.isEmpty() ? rangesOf(client, audioLink, headers, soundBytes) : QByteArray();
    if (!video || !sound) {
        extractError = client.lastError();
        return false;
    }
    if (!audioLink.isEmpty()) {
        if (!video->isEmpty()) m_playlists[QStringLiteral("video.m3u8")] = *video;
        if (!sound->isEmpty()) m_playlists[QStringLiteral("sound.m3u8")] = *sound;
        m_playlists[kPlaylist] = "#EXTM3U\n##" + QByteArray::number(videoBytes) + '+' + QByteArray::number(soundBytes)
            + "\n#EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID=\"sound\",NAME=\"sound\",LANGUAGE=\"und\",DEFAULT=YES,AUTOSELECT=YES,URI=\""
            + (sound->isEmpty() ? QUrl(audioLink).toEncoded() : QByteArray("sound.m3u8"))
            + "\"\n#EXT-X-STREAM-INF:BANDWIDTH=1,AUDIO=\"sound\"\n"
            + (video->isEmpty() ? QUrl(link).toEncoded() : QByteArray("video.m3u8")) + '\n';
    } else if (!video->isEmpty()) {
        m_playlists[kPlaylist] = *video;
    }
    // parts of the site's own playlist, or of files of other sizes, belong to something else
    QByteArray sizes;
    if (QFile before(tmpDir() + QLatin1Char('/') + kPlaylist); before.open(QIODevice::ReadOnly)) {
        before.readLine();
        sizes = before.readLine().trimmed();
    }
    if (sizes != m_playlists.value(kPlaylist).split('\n').value(1)) m_partsStale = true;
    m_bytes = videoBytes + soundBytes;
    return true;
}

qint64 DownloadTask::shortOfRoom(const QString &folder, qint64 needed) {
    qint64 free = std::numeric_limits<qint64>::max();
    if (freeSpaceOf) free = freeSpaceOf(folder);
    else if (const QStorageInfo disk(folder); disk.isValid()) free = disk.bytesAvailable();
    return needed > free ? needed - free : 0;
}

qint64 DownloadTask::roomNeeded() const {
    if (m_bytes <= 0) return 0;
    qint64 needed = 2 * m_bytes;
    for (QDirIterator it(tmpDir(), QDir::Files, QDirIterator::Subdirectories); it.hasNext();) needed -= it.nextFileInfo().size();
    return qMax<qint64>(needed, 0);
}

void DownloadTask::removeHalves() const {
    for (const char *half : {".part.mkv", ".part.mp4", ".mux.part.mkv", ".mux.part.mp4"}) QFile::remove(basePath() + QLatin1String(half));
}

void DownloadTask::prepareParts() {
    if (std::exchange(m_partsStale, false)) QDir(tmpDir()).removeRecursively();
    QDir(outDir()).removeRecursively();
    removeHalves();
    QDir().mkpath(tmpDir());
    for (auto it = m_playlists.cbegin(); it != m_playlists.cend(); ++it)
        if (QFile list(tmpDir() + QLatin1Char('/') + it.key()); list.open(QIODevice::WriteOnly)) list.write(it.value());
    QFile source(sourceFile());
    if (m_server.isEmpty() || !source.open(QIODevice::WriteOnly)) return;
    source.write(m_server.toUtf8() + '\n' + QByteArray::number(m_height) + '\n' + danmakuXml.toUtf8());
    for (const SubtitleFile &sub : std::as_const(subtitleFiles))
        source.write('\n' + QStringList{sub.path, sub.lang, sub.name, QString::number(sub.owned), QString::number(sub.danmaku)}
                                .join(QLatin1Char('\t')).toUtf8());
}

// prepareParts wrote the subtitles down, as a restart forgets them for a video kept whole
void DownloadTask::restoreSubtitles() {
    QFile source(sourceFile());
    if (!subtitleFiles.isEmpty() || !source.open(QIODevice::ReadOnly)) return;
    const QStringList lines = QString::fromUtf8(source.readAll()).split(QLatin1Char('\n'));
    if (lines.size() > 2 && QFileInfo::exists(lines[2])) danmakuXml = lines[2];
    for (const QString &line : lines.mid(3)) {
        const QStringList field = line.split(QLatin1Char('\t'));
        if (field.size() == 5 && QFileInfo(field[0]).size() > 0)
            subtitleFiles.append({field[0], field[1], field[2], field[3] == QLatin1String("1"), field[4] == QLatin1String("1")});
    }
}

void DownloadTask::refreshLink() {
    if (m_refreshPrimaryVideoUrl) {
        const QUrl refreshed = m_refreshPrimaryVideoUrl();
        if (!refreshed.isEmpty() && refreshed.isValid()) link = refreshed.toString();
    }
    if (HlsProxy *relay = HlsProxy::instance()) link = relay->forDownload(link, piecesPerSecond);
}

namespace {

// Matroska's codes have three letters and no script, which the name then has to tell
QString matroskaCode(const QString &lang) {
    const QString code = QLocale::languageToCode(QLocale::codeToLanguage(lang.section(QLatin1Char('-'), 0, 0)), QLocale::ISO639Part2B);
    return code.isEmpty() ? lang : code;
}

QString subtitleName(const QString &title, const QString &lang) {
    static const QRegularExpression unsafe(QStringLiteral("[\\x00-\\x1F:\"]"));
    const bool scriptless = lang.startsWith(QLatin1String("zh-")) && TrackLanguage::of({}, title) != lang;
    QString name = scriptless ? TrackLanguage::label(title, lang) : title;
    return name.remove(unsafe).simplified().left(40);
}

}

void DownloadTask::fetchSubtitles(Client &client, const QList<Track> &tracks) {
    const QString dir = Settings::tempDir() + QStringLiteral("/downloadsubs");
    QDir().mkpath(dir);
    const QString key = QString::fromLatin1(
        QCryptographicHash::hash(basePath().toUtf8(), QCryptographicHash::Md5).toHex().left(12));

    int index = 0;
    // read as the player does and written in UTF-8, the only charset ffmpeg takes unasked
    const auto add = [&](const QByteArray &bytes, QString lang, const QString &title, const CueFit &by = {}) {
        QString text = Cues::decode(bytes, lang);
        const CueSheet sheet = Cues::parse(text);
        if (sheet.cues.isEmpty() && sheet.signs.isEmpty()) return false;
        if (by.shift != 0 || by.rate != 1) text = Cues::retimed(text, by);
        if ((lang.isEmpty() || lang == QLatin1String("zh")) && !sheet.lang.isEmpty()) lang = sheet.lang;
        const char *type = text.contains(QLatin1String("[Script Info]")) ? "ass"
                         : QStringView(text).trimmed().startsWith(QLatin1String("WEBVTT")) ? "vtt" : "srt";
        QSaveFile out(QDir::cleanPath(QStringLiteral("%1/%2_%3.%4").arg(dir, key).arg(++index).arg(QLatin1String(type))));
        if (!out.open(QIODevice::WriteOnly) || out.write(text.toUtf8()) < 0 || !out.commit()) return false;
        subtitleFiles.append({out.fileName(), matroskaCode(lang), subtitleName(title, lang), true});
        return true;
    };
    m_missingSubtitles.clear();
    for (const Track &track : tracks) {
        if (m_cancel.isCancelled()) return;
        if (track.lang == QLatin1String("danmaku")) continue;
        static const QRegularExpression numbered(QStringLiteral(R"(-\d+$)"));
        QString lang = TrackLanguage::of(track.lang, track.title);
        if (lang.isEmpty()) lang = TrackLanguage::ofFile(QFileInfo(track.url.path()).completeBaseName().remove(numbered));
        QByteArray bytes;
        int code = 0;
        if (track.url.isLocalFile()) {
            if (QFile file(track.url.toLocalFile()); file.open(QIODevice::ReadOnly)) bytes = file.readAll();
        } else if (track.url.scheme() == QLatin1String("http") || track.url.scheme() == QLatin1String("https")) {
            const auto response = client.getBytes(track.url.toString(), headers);
            code = response.code;
            if (code == 200) bytes = response.bytes;
        } else {
            continue;
        }
        if (!bytes.isEmpty() && add(bytes, lang, track.title)) continue;
        if (m_cancel.isCancelled()) return;
        logWarn() << "Downloads" << displayName << "goes without the subtitle" << track.title << lang << code << track.url.toString();
        m_missingSubtitles << lang;
    }
    QStringList taken;
    for (const Subtitles::Kept &kept : Subtitles::readKept(addedSubtitles)) {
        QFile file(kept.path);
        // both lines can be of one file
        if (taken.contains(kept.path) || !QDir::isAbsolutePath(kept.path) || !file.open(QIODevice::ReadOnly)) continue;
        taken << kept.path;
        const QString source = kept.release.section(QLatin1Char('\t'), 0, 0);
        add(file.readAll(), kept.lang, source.isEmpty() ? kept.title : TrackLanguage::displayName(kept.lang) + QStringLiteral(" · ") + source,
            {kept.fit.shift + kept.delay, kept.fit.rate});
    }
}

void DownloadTask::fetchDanmaku(const Source &source) {
    if (!danmaku || !source.danmakuSource || source.danmakuKey.isEmpty() || m_cancel.isCancelled()) return;
    for (const SubtitleFile &sub : std::as_const(subtitleFiles))
        if (sub.danmaku) return;
    setProgressText(tr("Fetching danmaku…"));
    QFuture<QList<DanmakuComment>> comments = source.danmakuSource();
    // a cancel stops the wait; the fetch ends on its own
    while (!comments.isFinished() && !m_cancel.isCancelled()) QThread::msleep(50);
    if (m_cancel.isCancelled()) return;
    if (comments.resultCount() == 0) {
        logWarn() << "Downloads" << displayName << "is saved without danmaku: the fetch failed";
        return;
    }
    const QString dir = Settings::tempDir() + QStringLiteral("/downloadsubs");
    const QString file = DanmakuAss::writeFile(comments.result(), source.danmakuKey, *danmaku, dir).path;
    if (file.isEmpty()) {
        logInfo() << "Downloads" << displayName << "had no danmaku to save";
        return;
    }
    subtitleFiles.append({file, QString(), QStringLiteral("Danmaku"), true, true});
    QSaveFile xml(dir + QStringLiteral("/danmaku_%1.xml").arg(source.danmakuKey));
    if (xml.open(QIODevice::WriteOnly)) {
        xml.write(DanmakuAss::toXml(comments.result()));
        if (xml.commit()) danmakuXml = xml.fileName();
    }
}

DownloadTask::ToolFiles DownloadTask::toolFiles() const {
    static const QStringList videoTypes{"mp4", "mkv", "ts", "m4v", "mov", "webm", "flv"};
    static const QStringList audioTypes{"m4a", "aac", "mp3", "ac3", "eac3", "ec3", "opus", "ogg", "flac", "mka"};
    static const QStringList subtitleTypes{"srt", "vtt", "ass", "ssa"};
    const QFileInfoList found = QDir(outDir()).entryInfoList(QDir::Files);
    // the video has the asked name, a track adds its language; failing that, take the largest
    const QFileInfo *video = nullptr;
    for (const QFileInfo &file : found) {
        if (file.size() <= 0 || !videoTypes.contains(file.suffix().toLower())) continue;
        const auto named = [this](const QFileInfo &one) { return one.completeBaseName() == videoName; };
        if (!video || named(file) > named(*video) || (named(file) == named(*video) && file.size() > video->size())) video = &file;
    }
    ToolFiles files;
    if (video) files.video = video->absoluteFilePath();
    for (const QFileInfo &file : found) {
        const QString type = file.suffix().toLower();
        if (file.size() <= 0 || &file == video) continue;
        if (videoTypes.contains(type) || audioTypes.contains(type)) files.tracks << file.absoluteFilePath();
        else if (subtitleTypes.contains(type)) files.subtitles << file.absoluteFilePath();
    }
    return files;
}

// only the user's languages, as a site may list dozens and one is often gone
QString DownloadTask::subtitlesMissed() const {
    if (m_missingSubtitles.isEmpty()) return {};
    if (std::none_of(subtitleFiles.cbegin(), subtitleFiles.cend(), [](const SubtitleFile &sub) { return !sub.danmaku; }))
        return tr("Saved %1 without its subtitles.");
    const Settings &settings = Settings::instance();
    const QString second = settings.secondSubtitleLanguage();
    QStringList names;
    for (const QString &lang : {settings.subtitleLanguage(), second == QLatin1String("show") && m_provider ? m_provider->spokenLanguage() : second})
        if (std::any_of(m_missingSubtitles.cbegin(), m_missingSubtitles.cend(), [&](const QString &one) { return TrackLanguage::same(one, lang); })
            && std::none_of(subtitleFiles.cbegin(), subtitleFiles.cend(), [&](const SubtitleFile &sub) {
                   return !sub.danmaku && TrackLanguage::same(TrackLanguage::of(sub.lang, sub.name), lang);
               }))
            names << TrackLanguage::displayName(lang);
    return names.isEmpty() ? QString() : tr("Saved %1 without its %2 subtitles.").replace(QLatin1String("%2"), QLocale().createSeparatedList(names));
}

// the tool's mkv mux fails on timestampless frames yet exits 0
bool DownloadTask::place(Unplaced *unplaced) {
    // the Undo of a cancel is open, so nothing appears until it is over; a quit places it
    const auto held = [this, unplaced] { return unplaced->held = leaving && !m_quitting; };
    *unplaced = {};
    ToolFiles made = toolFiles();
    if (made.video.isEmpty()) return false;
    // the tool takes every language (E01.de.m4a, E01.ja.m4a), and players start with the first
    std::stable_partition(made.tracks.begin(), made.tracks.end(), [this](const QString &track) {
        return QFileInfo(track).completeBaseName().endsWith(QLatin1Char('.') + audioLang, Qt::CaseInsensitive);
    });
    // a pasted link can lead to a Matroska file
    QFile video(made.video);
    const bool matroska = video.open(QIODevice::ReadOnly) && video.read(4) == "\x1A\x45\xDF\xA3";
    video.close();
    m_useMkv.store(matroska || !subtitleFiles.isEmpty(), std::memory_order_release);
    QString name = QFileInfo(path()).fileName();
    // a scanner or a thumbnailer can hold a file just written for a moment
    const auto move = [this](const QString &from, const QString &to, QString *why) {
        for (int tries = 1; !Platform::replaceFile(from, to, why); ++tries) {
            if (tries == 5 || m_cancel.isCancelled()) return false;
            QThread::msleep(500);
        }
        return true;
    };

    QList<SubtitleFile> subtitles = subtitleFiles;
    for (const QString &file : made.subtitles) {
        const QString base = QFileInfo(file).completeBaseName();
        const QString tag = base.contains(QLatin1Char('.')) ? base.section(QLatin1Char('.'), -1) : QString();
        static const QRegularExpression language(QStringLiteral("^[a-z]{2,3}(-[a-z0-9]{2,4})?$"),
                                                 QRegularExpression::CaseInsensitiveOption);
        const bool isLanguage = language.match(tag).hasMatch();
        subtitles.append({file, isLanguage ? tag : QString(), isLanguage ? QString() : tag, false});
    }

    QString why;
    QString lost = subtitlesMissed();
    const auto tell = [&] {
        if (!lost.isEmpty()) MainWindow::instance().reportWarning(lost.arg(QFileInfo(path()).fileName()), tr("Downloads"));
    };
    if (!subtitles.isEmpty() || !made.tracks.isEmpty()) {
        m_useMkv.store(matroska || !subtitles.isEmpty(), std::memory_order_release);
        setProgressText(subtitles.isEmpty() ? tr("Saving…") : tr("Adding subtitles…"));
        QStringList args{"-y", "-hide_banner", "-loglevel", "error", "-i", QDir::toNativeSeparators(made.video)};
        for (const QString &track : made.tracks) args << "-i" << QDir::toNativeSeparators(track);
        for (const SubtitleFile &sub : std::as_const(subtitles)) args << "-i" << QDir::toNativeSeparators(sub.path);
        args << "-map" << "0:v" << "-map" << "0:a?";
        for (int i = 0; i < made.tracks.size(); ++i)
            args << "-map" << QStringLiteral("%1:a?").arg(1 + i);
        for (int i = 0; i < subtitles.size(); ++i)
            args << "-map" << QString::number(1 + made.tracks.size() + i);
        args << "-c" << "copy";
        if (!audioLink.isEmpty()) args << "-metadata:s:v:0" << "title=" + videoTitle << "-metadata:s:a:0" << "title=" + audioTitle;
        args << subtitleOptions(subtitles, danmakuXml) << QDir::toNativeSeparators(muxPath());

        // the output is a second copy of the video with everything in it
        qint64 needed = QFileInfo(made.video).size();
        for (const QString &track : made.tracks) needed += QFileInfo(track).size();
        for (const SubtitleFile &sub : std::as_const(subtitles)) needed += QFileInfo(sub.path).size();
        if ((unplaced->missing = shortOfRoom(folder, needed)) > 0) return false;

        QProcess mux;
        mux.start(ffmpegPath(), args);
        const QDeadlineTimer deadline(10 * 60 * 1000);
        const auto stopped = [this] { return m_cancel.isCancelled() && !m_quitting; };
        while (!mux.waitForFinished(250) && mux.state() != QProcess::NotRunning && !stopped() && !deadline.hasExpired()) {}
        if (stopped()) {
            mux.kill();
            mux.waitForFinished();
            QFile::remove(muxPath());
            return false;
        }
        if (mux.state() != QProcess::NotRunning) {
            mux.kill();
            why = QStringLiteral("timed out");
        } else if (mux.error() == QProcess::FailedToStart) {
            why = mux.errorString();
        } else if (mux.exitCode() != 0) {
            why = QString::fromUtf8(mux.readAllStandardError()).trimmed();
        } else if (!move(muxPath(), partPath(), &why)) {
            logWarn() << "Downloads" << displayName << "could not rename" << muxPath() << why;
            unplaced->why = tr("Could not save %1. Close what is using it.").arg(name);
            return false;
        } else if (held()) {
            return false;
        } else if (move(partPath(), path(), &why)) {
            tell();
            QDir(outDir()).removeRecursively();
            return true;
        } else {
            // the video is whole, so a retry only moves it
            logWarn() << "Downloads" << displayName << "could not move" << partPath() << "to" << path() << why;
            unplaced->why = tr("Could not save %1. Close what is using it.").arg(name);
            return false;
        }
        QFile::remove(muxPath());
        m_useMkv.store(matroska, std::memory_order_release);
        // measured once the half is gone, which had filled the disk by itself
        if ((unplaced->missing = shortOfRoom(folder, QFileInfo(made.video).size())) > 0) {
            logWarn() << "Downloads" << displayName << "found no room for its subtitles or audio:" << why;
            return false;
        }
        // a video without its audio would play silent, so it waits in .out for a retry to mux
        if (!made.tracks.isEmpty()) {
            logWarn() << "Downloads" << displayName << "could not add its audio:" << why;
            unplaced->why = tr("Could not add the audio to %1.").arg(name);
            return false;
        }
        logWarn() << "Downloads" << displayName << "kept its video without its subtitles:" << why;
        name = QFileInfo(path()).fileName();
        // the tool's own subtitles still go beside the video, so only the fetched ones are lost
        bool lostSubs = false, lostDanmaku = false;
        for (const SubtitleFile &sub : std::as_const(subtitleFiles)) (sub.danmaku ? lostDanmaku : lostSubs) = true;
        if (lostSubs || lostDanmaku)
            lost = lostSubs && lostDanmaku ? tr("Saved %1 without its subtitles and danmaku.")
                 : lostDanmaku         ? tr("Saved %1 without its danmaku.") : tr("Saved %1 without its subtitles.");
    }
    if (held()) return false;
    if (!move(made.video, path(), &why)) {
        logWarn() << "Downloads" << displayName << "could not move" << made.video << "to" << path() << why;
        unplaced->why = tr("Could not save %1. Close what is using it.").arg(name);
        return false;
    }
    for (const QString &file : made.tracks + made.subtitles) {
        if (!Platform::replaceFile(file, folder + QLatin1Char('/') + QFileInfo(file).fileName(), &why))
            logWarn() << "Downloads" << displayName << "left" << file << "behind:" << why;
    }
    tell();
    QDir(outDir()).removeRecursively();
    return true;
}

void DownloadTask::prepareSubtitles() {
    for (int i = subtitleFiles.size() - 1; i >= 0; --i)
        if (QFileInfo(subtitleFiles[i].path).size() <= 0) subtitleFiles.removeAt(i);
    m_useMkv.store(!subtitleFiles.isEmpty(), std::memory_order_release);
}

void DownloadTask::discardSubtitles() {
    for (const SubtitleFile &sub : subtitleFiles)
        if (sub.owned) QFile::remove(sub.path);
    subtitleFiles.clear();
    if (!danmakuXml.isEmpty()) QFile::remove(std::exchange(danmakuXml, {}));
}

void DownloadTask::setProgressValue(int value) {
    QMetaObject::invokeMethod(this, [this, value]() {
        if (m_progressValue == value) return;
        m_progressValue = value;

        const qint64 now = QDateTime::currentMSecsSinceEpoch();
        if (m_startTimeMs == 0) { m_startTimeMs = now; m_startProgress = value; }
        const double elapsed = (now - m_startTimeMs) / 1000.0;
        const int done = value - m_startProgress;
        m_rate = done > 0 && elapsed > 2.0 ? done / elapsed : 0;
        if (m_rate > 0 && value < 100)
            m_etaText = formatEta(int((100 - value) / m_rate));
        else
            m_etaText.clear();
        rebuildStats();
    }, Qt::AutoConnection);
}

void DownloadTask::setProgressText(const QString &text) {
    QMetaObject::invokeMethod(this, [this, text]() {
        if (m_progressText == text) return;
        m_progressText = text;
    }, Qt::AutoConnection);
}

void DownloadTask::setDetail(const QString &text) {
    QMetaObject::invokeMethod(this, [this, text]() { m_detail = text; }, Qt::AutoConnection);
}

void DownloadTask::setSpeed(const QString &speed) {
    QMetaObject::invokeMethod(this, [this, speed]() {
        if (m_speed == speed) return;
        m_speed = speed;
        rebuildStats();
    }, Qt::AutoConnection);
}

double DownloadTask::bytesPerSecond() const {
    static const QRegularExpression amount(QStringLiteral(R"(^([\d.]+)\s*([KMGTP]?)i?B)"));
    const auto match = amount.match(m_speed);
    if (!match.hasMatch()) return 0;
    const QString unit = match.captured(2);
    const int thousands = unit.isEmpty() ? 0 : int(QStringLiteral("KMGTP").indexOf(unit)) + 1;
    return match.captured(1).toDouble() * std::pow(1024.0, thousands);
}

void DownloadTask::resetStats() {
    QMetaObject::invokeMethod(this, [this]() {
        m_startTimeMs = 0;
        m_rate = 0;
        m_speed.clear();
        m_etaText.clear();
        m_stats.clear();
    }, Qt::AutoConnection);
}

void DownloadTask::rebuildStats() {
    QStringList parts;
    if (!m_speed.isEmpty())   parts << m_speed;
    if (!m_etaText.isEmpty()) parts << tr("%1 left").arg(m_etaText);
    m_stats = parts.join(QStringLiteral(" · "));
}

QString DownloadTask::formatEta(int seconds) {
    if (seconds < 0) seconds = 0;
    int h = seconds / 3600, m = (seconds % 3600) / 60, s = seconds % 60;
    if (h > 0)
        return QString("%1:%2:%3").arg(h).arg(m, 2, 10, QChar('0')).arg(s, 2, 10, QChar('0'));
    return QString("%1:%2").arg(m, 2, 10, QChar('0')).arg(s, 2, 10, QChar('0'));
}
