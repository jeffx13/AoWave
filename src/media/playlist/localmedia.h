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
ParsedUrl parseText(QString text);

// Qt calls a site's link that begins with a slash an absolute path too
bool onThisPc(const QString &link);

QString playablePatterns();
QStringList playableExtensions();

inline const QString kReleaseTags = QStringLiteral(R"(\d{3,4}p|bluray|bdrip|web-?dl|webrip|dvdrip|hdtv)");

bool loadFolder(const QUrl &url, const QSharedPointer<PlaylistItem> &playlist,
                const std::function<bool(const QString &)> &isRegistered,
                int curDepth = 0, int maxDepth = 1, int *folders = nullptr);

}
