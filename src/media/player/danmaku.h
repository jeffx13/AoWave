#pragma once
#include "providers/showdata.h"
#include <QList>
#include <QString>
#include <QStringList>

struct DanmakuOptions {
    bool    enabled      = true;
    int     opacityPct   = 80;
    int     fontScalePct = 100;
    int     speedPct     = 100;
    int     areaPct      = 75;
    int     minWeight    = 0;
    int     maxOnScreen  = 60;

    QString font         = QStringLiteral("Microsoft YaHei");
    bool    bold         = false;
    int     outline      = 1;

    bool blockScroll = false;
    bool blockTop    = false;
    bool blockBottom = false;
    bool blockColour = false;
    bool blockRepeat = true;
    // mode 7, positioned comments
    bool blockSpecial = false;
    // each a word, or a /pattern/, matched without case
    QStringList blockWords;
    // while a subtitle shows, comments leave the bottom of the picture to it
    bool avoidSubs = true;
    bool subtitleShown = false;

    static DanmakuOptions current();
    static void set(const DanmakuOptions &options);
};

namespace DanmakuAss {

// the share of the picture comments may use, less a shown subtitle's band
int areaPct(const DanmakuOptions &options);

// empty when nothing is left to show, unless keepEmpty asks for a file that clears a shown track
QString writeFile(QList<DanmakuComment> comments, const QString &cacheKey,
                  const DanmakuOptions &options, const QString &outDir, bool keepEmpty = false);

void pruneCache(const QString &cacheDir);

QByteArray toXml(const QList<DanmakuComment> &comments);
QList<DanmakuComment> fromXml(const QByteArray &xml);

QList<DanmakuComment> fromVideoFile(const QString &path, const QString &ffmpeg, const QString &cacheDir);

}
