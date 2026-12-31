#pragma once
#include <QByteArray>
#include <QList>
#include <QString>
#include <utility>

// times are in seconds
struct Cue {
    double  start = 0;
    double  end = 0;
    QString text;
    // from, length
    QList<std::pair<int, int>> italics;
    bool    top = false;
    bool operator==(const Cue &) const = default;
};

struct CueSheet {
    QList<Cue> cues;
    QList<Cue> other;
    // codes such as zh-Hans, ja or en, empty where there is too little to tell
    QString    lang, otherLang;
    QByteArray signs;
    bool       styled = false;
};

struct CueFit {
    double shift = 0;
    double rate = 1;
    double share = 0;
    bool   good = false;
};

namespace Cues {

QString decode(const QByteArray &bytes, const QString &lang = {});

CueSheet parse(const QString &text);

// the language its script tells, empty for the Latin alphabet
QString scriptLanguage(const QList<Cue> &cues);

CueFit fit(const QList<Cue> &cues, const QList<Cue> &reference);
QList<Cue> moved(QList<Cue> cues, const CueFit &by);
QString retimed(const QString &text, const CueFit &by);

QList<Cue> together(QList<Cue> second, const QList<Cue> &first);

QList<Cue> at(const QList<Cue> &cues, double time);

}
