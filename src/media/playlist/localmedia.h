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

// the patterns a folder lists as playable, space-separated as a file dialog's filter wants them
QString playablePatterns();

bool loadFolder(const QUrl &url, const QSharedPointer<PlaylistItem> &playlist,
                const std::function<bool(const QString &)> &isRegistered,
                int curDepth = 0, int maxDepth = 1, int *folders = nullptr);

}
