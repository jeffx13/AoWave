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

// browsers copy a command for Bash, with $'' where a text needs escapes, or for cmd, whose escape is ^
QStringList shellWords(QString command) {
    if (command.contains(QLatin1String("^\""))) {
        static const QRegularExpression caret(QStringLiteral("\\^(.)"), QRegularExpression::DotMatchesEverythingOption);
        command.replace(caret, QStringLiteral("\\1"));
    }
    QStringList words;
    QString word;
    QChar quote;
    bool begun = false, escapes = false;
    for (qsizetype i = 0; i < command.size(); ++i) {
        const QChar c = command.at(i), next = i + 1 < command.size() ? command.at(i + 1) : QChar();
        if (c == u'\\' && !next.isNull() && (quote != u'\'' || escapes)) {
            ++i;
            if (escapes && next == u'u') {
                word += QChar(command.mid(i + 1, 4).toUShort(nullptr, 16));
                i += 4;
            } else if (next != u'\n' && next != u'\r') {
                if (quote == u'"' && !QStringView(u"\"\\$`").contains(next)) word += c;
                word += next;
                begun = true;
            }
        } else if (quote.isNull() && c == u'$' && next == u'\'') {
            escapes = true;
        } else if (quote.isNull() ? c == u'\'' || c == u'"' : c == quote) {
            if (!quote.isNull()) escapes = false;
            quote = quote.isNull() ? c : QChar();
            begun = true;
        } else if (quote.isNull() && c.isSpace()) {
            if (begun) words << word;
            word.clear();
            begun = false;
        } else {
            word += c;
            begun = true;
        }
    }
    if (begun) words << word;
    return words;
}

LocalMedia::ParsedUrl parseCurlCommand(const QString &command) {
    static const QHash<QString, QString> headers{{"-H", {}}, {"--header", {}}, {"-b", "Cookie: "}, {"--cookie", "Cookie: "},
                                                 {"-A", "User-Agent: "}, {"--user-agent", "User-Agent: "}, {"-e", "Referer: "}, {"--referer", "Referer: "}};
    const QStringList words = shellWords(command);
    QString link;
    QStringList sent;
    for (qsizetype i = 1; i < words.size(); ++i) {
        const QString &word = words.at(i);
        if (const auto header = headers.constFind(word); header != headers.cend()) sent << *header + words.value(++i);
        else if (link.isEmpty() && (word.contains(QLatin1String("://")) || (i == 1 && !word.startsWith(QLatin1Char('-'))))) link = word;
    }
    LocalMedia::ParsedUrl parsed;
    if (link.isEmpty()) return parsed;
    parsed.raw = (QStringList{link} + sent).join(QLatin1Char('|'));
    parsed.url = QUrl::fromUserInput(link);
    return parsed;
}

}

namespace LocalMedia {

bool onThisPc(const QString &link) {
    return link.startsWith(QLatin1String("//")) || link.startsWith(QLatin1String("\\\\")) || (link.size() > 1 && link.at(1) == QLatin1Char(':'));
}

QString playablePatterns() { return kPlayableExtensions.join(QLatin1Char(' ')); }

QStringList playableExtensions() {
    QStringList suffixes;
    for (const QString &pattern : kPlayableExtensions) suffixes << pattern.mid(2);
    return suffixes;
}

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
        // the URL drops the headers after "|", which can hold a sign-in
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
    // a download's work files sit beside finished ones (DownloadTask::partPath, tmpDir, outDir)
    const auto isWorkFile = [](const QFileInfo &info) {
        const QString name = info.fileName();
        return info.isDir() ? name.endsWith(QLatin1String(".tmp"), Qt::CaseInsensitive)
                                  || name.endsWith(QLatin1String(".out"), Qt::CaseInsensitive)
                            : name.endsWith(QLatin1String(".part.mkv"), Qt::CaseInsensitive)
                                  || name.endsWith(QLatin1String(".part.mp4"), Qt::CaseInsensitive);
    };
    QFileInfoList fileEntries = playlistDir.entryInfoList(kPlayableExtensions, QDir::Files | QDir::NoDotAndDotDot);
    QFileInfoList dirEntries = playlistDir.entryInfoList(QStringList(), QDir::Dirs | QDir::NoDotAndDotDot);
    fileEntries.removeIf(isWorkFile);
    dirEntries.removeIf(isWorkFile);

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

    // an episode number is not taken from a title, a year or a size such as 720p
    static const QRegularExpression fileNames[] = {
        QRegularExpression{R"([Ss](?<S>\d{1,2})[Ee](?<E>\d{1,3})[\s\-\.]*(?<title>[^\(\)\[\]]+\w)?.*?\.\w{2,4}$)"},
        QRegularExpression{R"([ _]-[ _](?!(?:19|20)\d\d(?!\d))(?<E>\d{1,4}(?:\.5(?!\d))?)(?:v\d)?(?=\s*[-_\[\(]|\.\w{2,4}$)[\s\-_]*(?<title>[^\(\)\[\]]+\w)?.*?\.\w{2,4}$)"},
        // Show E06, Show EP06, Show Episode 6, 剧名 第6集
        QRegularExpression{R"((?:[\s_.\])][Ee](?:[Pp](?:isode)?\.?\s?)?|第\s*)(?<E>\d{1,4}(?:\.5(?!\d))?)(?:v\d)?\s*[集话話回]?(?![\p{L}\d])[\s\-_.]*(?<title>[^\(\)\[\]]+[\p{L}\d])?.*?\.\w{2,4}$)"},
        QRegularExpression{R"( (?<E>\d{2,3}(?:\.5(?!\d))?)(?![\dpPiIkK]) ?[\s\-]*(?<title>[^\(\)\[\]]+\w)?.*?\.\w{2,4}$)"},
        // Show.06.1080p and Show.07.5, not H.264, 5.1 or a picture's height
        QRegularExpression{R"((?<![HhXx])[._](?!(?:480|576|720)(?!\d))(?<E>\d{2,3}(?:\.5(?!\d))?|\d\.5(?!\d))(?=(?:[._].*)?\.\w{2,4}$))"}};

    for (int i = 0; i < fileEntries.count(); ++i) {
        const QFileInfo &fileInfo = fileEntries[i];

        static const QRegularExpression ownName{
            R"(^(?:[Ss](?<S>\d{1,2}))?[Ee](?<E>\d{1,4}(?:\.\d)?)(?:\.\s*(?<title>.+?))?\.\w{2,4}$)"};
        const QRegularExpressionMatch own = ownName.match(fileInfo.fileName());
        QRegularExpressionMatch match;
        for (const QRegularExpression &form : fileNames)
            if (!match.hasMatch()) match = form.match(fileInfo.fileName());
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
            static const QRegularExpression made(QStringLiteral("(?:^|[\\s._]+)(?:%1)\\b.*$").arg(kReleaseTags), QRegularExpression::CaseInsensitiveOption);
            title = match.captured("title").remove(made).simplified();
            season = match.captured("S").toInt();
            const float ep = match.captured("E").toFloat(&ok);
            episodeNumber = ok ? ep : i;
        } else {
            title = fileInfo.completeBaseName().simplified();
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
