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
    // a two-language file's other language, empty in any other
    QList<Cue> other;
    // codes such as zh-Hans, ja or en, empty where there is too little to tell
    QString    lang, otherLang;
    // a styled file of only the lines placed in the picture
    QByteArray signs;
    bool       styled = false;
};

struct CueFit {
    double shift = 0;
    double rate = 1;
    // of the shorter list, the part that starts together with a line of the other
    double share = 0;
    // whether that is more than two episodes of the same length would share by chance
    bool   good = false;
};

namespace Cues {

// lang is the claimed language, which picks a charset the bytes do not name
QString decode(const QByteArray &bytes, const QString &lang = {});

// SubRip, WebVTT or ASS, told apart by content; empty for anything else
CueSheet parse(const QString &text);

// the language its script tells, empty for the Latin alphabet
QString scriptLanguage(const QList<Cue> &cues);

// reference is a file known to fit the video
CueFit fit(const QList<Cue> &cues, const QList<Cue> &reference);
QList<Cue> moved(QList<Cue> cues, const CueFit &by);
// keeps the file's styles and drops lines that then end before the video begins
QString retimed(const QString &text, const CueFit &by);

// snaps second's times to first's where they nearly match, so both change at once
QList<Cue> together(QList<Cue> second, const QList<Cue> &first);

QList<Cue> at(const QList<Cue> &cues, double time);

}
