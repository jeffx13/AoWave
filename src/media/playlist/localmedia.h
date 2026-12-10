#pragma once
#include <QUrl>
#include <QString>
#include <QSharedPointer>
#include <functional>

class PlaylistItem;

namespace LocalMedia {

struct ParsedUrl {
    QUrl url;
    QString raw;
    bool valid = false;
};

ParsedUrl parse(QUrl url);
// pasted text, a link with any headers after "|" or a curl command
ParsedUrl parseText(QString text);

// Qt calls a site's link that begins with a slash an absolute path too
bool onThisPc(const QString &link);

// playable file patterns, space-separated as a file dialog's filter wants them
QString playablePatterns();
QStringList playableExtensions();

// what a release's file name goes on with after the title, as a pattern
inline const QString kReleaseTags = QStringLiteral(R"(\d{3,4}p|bluray|bdrip|web-?dl|webrip|dvdrip|hdtv)");

bool loadFolder(const QUrl &url, const QSharedPointer<PlaylistItem> &playlist,
                const std::function<bool(const QString &)> &isRegistered,
                int curDepth = 0, int maxDepth = 1, int *folders = nullptr);

}
