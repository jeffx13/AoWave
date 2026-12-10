#include "media/playlist/localmedia.h"
#include "providers/showdata.h"
#include "app/logger.h"
#include <QClipboard>
#include <QDir>
#include <QFileInfo>
#include <QGuiApplication>
#include <QRegularExpression>

namespace {

const QStringList kPlayableExtensions{
    "*.mp4", "*.mkv", "*.avi", "*.mp3", "*.flac", "*.wav", "*.ogg", "*.webm", "*.m3u8", "*.mov",
    "*.ts", "*.m2ts", "*.mts", "*.m4v", "*.flv", "*.wmv", "*.m4a", "*.opus",
    "*.mpg", "*.mpeg", "*.rmvb", "*.rm", "*.3gp", "*.vob", "*.ogv", "*.asf"
};

LocalMedia::ParsedUrl parseCurlCommand(const QString &command) {
    static const QRegularExpression urlRe(R"(curl\s+'([^']+)')");
    static const QRegularExpression headerRe(R"(-H\s+'([^']+)')");

    LocalMedia::ParsedUrl parsed;
    const auto urlMatch = urlRe.match(command);
    if (!urlMatch.hasMatch()) return parsed;

    QStringList parts{urlMatch.captured(1)};
    for (auto it = headerRe.globalMatch(command); it.hasNext(); )
        parts << it.next().captured(1);
    parsed.raw = parts.join('|');
    parsed.url = QUrl::fromUserInput(urlMatch.captured(1));
    return parsed;
}

}

namespace LocalMedia {

QString playablePatterns() { return kPlayableExtensions.join(QLatin1Char(' ')); }

ParsedUrl parse(QUrl url) {
    if (!url.isEmpty())
        return {url, url.toString(), url.isValid()};
    return parseText(QGuiApplication::clipboard()->text());
}

ParsedUrl parseText(QString text) {
    text = text.trimmed();
    ParsedUrl parsed;
    if (text.startsWith("curl")) {
        parsed = parseCurlCommand(text);
    } else {
        if (text.startsWith('"')) text.remove(0, 1);
        if (text.endsWith('"')) text.chop(1);
        // the link alone, as from a curl command: the headers after "|" can hold a sign-in
        parsed.url = QUrl::fromUserInput(text.section(QLatin1Char('|'), 0, 0));
        parsed.raw = text;
    }
    parsed.valid = parsed.url.isValid();
    return parsed;
}

bool loadFolder(const QUrl &url, const QSharedPointer<PlaylistItem> &playlist,
                const std::function<bool(const QString &)> &isRegistered,
                int curDepth, int maxDepth, int *folders) {
    if (!url.isValid() || !url.isLocalFile()) return false;

    QFileInfo pathInfo(url.toLocalFile());
    if (!pathInfo.exists()) {
        logWarn() << "Player" << pathInfo.absoluteFilePath() << "doesn't exist";
        return false;
    }

    QDir playlistDir = pathInfo.isDir() ? QDir(url.toLocalFile()) : pathInfo.dir();
    QFileInfoList fileEntries = playlistDir.entryInfoList(kPlayableExtensions, QDir::Files | QDir::NoDotAndDotDot);
    QFileInfoList dirEntries = playlistDir.entryInfoList(QStringList(), QDir::Dirs | QDir::NoDotAndDotDot);

    playlist->name = playlistDir.dirName();
    playlist->displayName = playlistDir.dirName();
    playlist->link = playlistDir.absolutePath();
    playlist->type |= PlaylistItem::Type::Local;
    playlist->clear();

    if (fileEntries.isEmpty() && dirEntries.isEmpty() && pathInfo.isDir()) return false;

    playlist->setCurrentIndex(-1);
    const QString requestedFile = pathInfo.isDir() ? QString() : pathInfo.absoluteFilePath();
    // a file opened by name plays whatever its type; mpv says if it cannot
    if (!requestedFile.isEmpty() && !fileEntries.contains(pathInfo)) fileEntries.append(pathInfo);

    static const QRegularExpression fileNameRegex{
        // an episode number is not part of a year or a size such as 720p
        R"((?:[Ss](?<S>\d{1,2})[Ee](?<E>\d{1,3})[\s\-\.]*| (?<episode>\d{2,3})(?![\dpPiIkK]) ?[\s\-]*)(?<title>[^\(\)]+\w)?.*?\.\w{3,4}$)"};

    for (int i = 0; i < fileEntries.count(); ++i) {
        const QFileInfo &fileInfo = fileEntries[i];

        static const QRegularExpression ownName{
            R"(^(?:[Ss](?<S>\d{1,2}))?[Ee](?<E>\d{1,4}(?:\.\d)?)(?:\.\s*(?<title>.+?))?\.\w{3,4}$)"};
        const QRegularExpressionMatch own = ownName.match(fileInfo.fileName());
        const QRegularExpressionMatch match = fileNameRegex.match(fileInfo.fileName());
        QString title;
        int season = 0;
        float episodeNumber = -1;
        bool ok = false;

        if (own.hasMatch()) {
            title = own.captured("title").simplified();
            season = own.captured("S").toInt();
            episodeNumber = own.captured("E").toFloat(&ok);
            if (!ok) episodeNumber = i;
        } else if (match.hasMatch()) {
            title = match.captured("title").simplified();
            season = match.captured("S").toInt();
            const QString episodeStr = match.hasCaptured("E") ? match.captured("E").simplified()
                                                              : match.captured("episode").simplified();
            const float ep = episodeStr.toFloat(&ok);
            episodeNumber = ok ? ep : i;
        } else {
            title = fileInfo.baseName().simplified();
            const float ep = title.toFloat(&ok);
            if (ok) {
                episodeNumber = ep;
                title.clear();
            }
        }

        playlist->emplaceBack(season, episodeNumber, fileInfo.absoluteFilePath(), title, true);

        if (!requestedFile.isEmpty() && fileInfo.absoluteFilePath().compare(requestedFile, Qt::CaseInsensitive) == 0)
            playlist->setCurrentIndex(playlist->count() - 1);
    }

    if (curDepth + 1 < maxDepth) {
        // the scan runs on the GUI thread, so a drive root or a home folder stops early
        int left = 300;
        if (!folders) folders = &left;
        for (const QFileInfo &dirInfo : std::as_const(dirEntries)) {
            const QString path = dirInfo.absoluteFilePath();
            if (isRegistered(path)) continue;
            if (--*folders < 0) {
                if (*folders == -1) logWarn() << "Player" << "Stopped scanning folders at" << path << "after 300";
                break;
            }
            auto subPlaylist = QSharedPointer<PlaylistItem>::create();
            if (loadFolder(QUrl::fromLocalFile(path), subPlaylist, isRegistered, curDepth + 1, maxDepth, folders)
                && !subPlaylist->isEmpty())
                playlist->append(subPlaylist);
        }
    }

    if (playlist->isEmpty()) return false;
    playlist->sort();
    return true;
}

}
