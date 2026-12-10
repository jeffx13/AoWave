#include "media/player/danmaku.h"
#include "app/hans.h"
#include "app/logger.h"
#include "net/html.h"
#include "system/platform.h"
#include <QColor>
#include <QCryptographicHash>
#include <QDir>
#include <QFileInfo>
#include <QJsonArray>
#include <QJsonDocument>
#include <QMutex>
#include <QProcess>
#include <QRegularExpression>
#include <QSaveFile>
#include <QSet>
#include <QUuid>
#include <algorithm>
#include <bit>
#include <limits>

namespace {

constexpr int    kResX        = 1920;
constexpr int    kResY        = 1080;
constexpr int    kTopMargin   = 8;
constexpr double kBaseFont    = 48.0;
constexpr double kStaticSecs  = 5.0;
constexpr double kScrollSecs  = 10.0;
constexpr int    kMaxTextLen  = 100;
constexpr int    kRepeatWindowMs = 5000;
// one subtitle takes about the bottom 15%, two the bottom quarter, raised ones more
constexpr int    kClearOfSubsPct[2][3] = {{100, 85, 75}, {100, 70, 63}};

struct Layout {
    QString     key;
    QByteArray  fingerprint;
    QStringList events;
    QList<int>  rows;
    bool        laidOut = false;
};
QMutex g_layoutMutex;
Layout g_layout;

// the font and, without positioned comments, the opacity reach only the document's style line
QByteArray layoutFingerprint(const DanmakuOptions &o, int rawCount, bool positionedComments) {
    return QByteArray::number(o.fontScalePct) + "|"
         + QByteArray::number(o.speedPct)     + "|" + QByteArray::number(DanmakuAss::areaPct(o))
         + "|" + QByteArray::number(o.minWeight) + "|" + QByteArray(reinterpret_cast<const char *>(o.minLikes.data()), sizeof(o.minLikes))
         + "|" + QByteArray::number(o.atOnce) + "|" + QByteArray::number(positionedComments ? o.opacityPct : -1)
         + "|" + (o.blockScroll ? "1" : "0") + (o.blockTop ? "1" : "0")
         + (o.blockBottom ? "1" : "0") + (o.blockColour ? "1" : "0")
         + (o.blockRepeat ? "1" : "0") + (o.blockSpecial ? "1" : "0")
         + "|" + o.blockWords.join(QChar(0x1f)).toUtf8()
         + "|" + (o.simplify ? "1" : "0") + "|" + o.mix.toUtf8()
         + "|" + QByteArray::number(o.shown.width()) + "x" + QByteArray::number(o.shown.height())
         + "|" + QByteArray::number(rawCount);
}

bool isWide(char32_t cp) {
    return (cp >= 0x1100 && cp <= 0x115F) || (cp >= 0x2E80 && cp <= 0x303E)
        || (cp >= 0x3041 && cp <= 0x33FF) || (cp >= 0x3400 && cp <= 0x4DBF)
        || (cp >= 0x4E00 && cp <= 0x9FFF) || (cp >= 0xA000 && cp <= 0xA4CF)
        || (cp >= 0xAC00 && cp <= 0xD7A3) || (cp >= 0xF900 && cp <= 0xFAFF)
        || (cp >= 0xFE30 && cp <= 0xFE6F) || (cp >= 0xFF00 && cp <= 0xFF60)
        || (cp >= 0xFFE0 && cp <= 0xFFE6) || (cp >= 0x20000 && cp <= 0x2FFFD)
        || (cp >= 0x30000 && cp <= 0x3FFFD);
}

double textWidth(const QString &text, double fontPx) {
    double em = 0.0;
    for (char32_t cp : text.toUcs4())
        em += isWide(cp) ? 1.0 : 0.55;
    return fontPx * em;
}

QString sanitize(const QString &raw) {
    QString out;
    out.reserve(raw.size());
    for (QChar ch : raw) {
        const char16_t u = ch.unicode();
        if (u == u'\n' || u == u'\r' || u == u'\t') out += u' ';
        else if (u < 0x20)                          continue;
        else if (u == u'{')                         out += QChar(0xFF5B);
        else if (u == u'}')                         out += QChar(0xFF5D);
        else if (u == u'\\')                        out += QChar(0xFF3C);
        else                                        out += ch;
    }
    return out.simplified();
}

QString assTime(double seconds) {
    if (seconds < 0) seconds = 0;
    int cs = int(qRound(seconds * 100.0));
    const int h = cs / 360000; cs %= 360000;
    const int m = cs / 6000;   cs %= 6000;
    const int s = cs / 100;    cs %= 100;
    return QStringLiteral("%1:%2:%3.%4")
        .arg(h).arg(m, 2, 10, QLatin1Char('0'))
        .arg(s, 2, 10, QLatin1Char('0')).arg(cs, 2, 10, QLatin1Char('0'));
}

struct Line {
    double at, width;
};
using Lane = std::vector<Line>;

Lane::const_iterator from(const Lane &lane, double t) {
    return std::lower_bound(lane.begin(), lane.end(), t, [](const Line &line, double at) { return line.at < at; });
}

template <typename Gap>
bool fits(const Lane &lane, double t, const Gap &gap) {
    const auto next = from(lane, t);
    return (next == lane.end() || next->at - t >= gap(*next))
        && (next == lane.begin() || t - std::prev(next)->at >= gap(*std::prev(next)));
}

// how many comments each tenth of a second has on screen
class Crowd {
public:
    explicit Crowd(int most) : m_most(most) {}
    bool hasRoom(double t, double secs) const {
        if (m_most <= 0) return true;
        const auto [first, last] = tenths(t, secs);
        for (size_t i = first; i <= last && i < m_count.size(); ++i)
            if (m_count[i] >= m_most) return false;
        return true;
    }
    void add(double t, double secs) {
        if (m_most <= 0) return;
        const auto [first, last] = tenths(t, secs);
        if (last >= m_count.size()) m_count.resize(last + 1);
        for (size_t i = first; i <= last; ++i) ++m_count[i];
    }

private:
    // bounded to a day, as a comment's time may claim any length
    static std::pair<size_t, size_t> tenths(double t, double secs) {
        const auto tenth = [](double at) { return size_t(qBound(0.0, at * 10, 864000.0)); };
        return {tenth(t), tenth(t + secs)};
    }
    std::vector<int> m_count;
    int m_most;
};

QString colourTag(quint32 rgb) {
    rgb &= 0xFFFFFFu;
    if (rgb == 0xFFFFFFu) return {};
    const quint32 r = (rgb >> 16) & 0xFF, g = (rgb >> 8) & 0xFF, b = rgb & 0xFF;
    const QString hex = QStringLiteral("%1%2%3")
        .arg(b, 2, 16, QLatin1Char('0')).arg(g, 2, 16, QLatin1Char('0'))
        .arg(r, 2, 16, QLatin1Char('0')).toUpper();
    QString tag = QStringLiteral("\\c&H%1&").arg(hex);
    if (0.299 * r + 0.587 * g + 0.114 * b < 60.0)
        tag += QStringLiteral("\\3c&HFFFFFF&");
    return tag;
}

struct LaneGrid {
    double fontPx;
    int    height;
    int    count;
    double scrollSecs;
};

LaneGrid gridOf(const DanmakuOptions &o) {
    LaneGrid grid;
    grid.fontPx = kBaseFont * o.fontScalePct / 100.0;
    grid.height = qMax(1, int(qRound(grid.fontPx * 1.15)));
    grid.count  = qBound(1, int((kResY * DanmakuAss::areaPct(o) / 100.0 - kTopMargin) / grid.height), 64);
    grid.scrollSecs = kScrollSecs * 100.0 / qMax(1, o.speedPct);
    return grid;
}

// likes by powers of two, as arrival order fills the lanes best; then the rating
std::pair<int, int> rankOf(const DanmakuComment &c) {
    return {c.likes < 0 ? 0 : int(std::bit_width(unsigned(c.likes) + 1)), c.weight};
}

QString gradientText(const QString &text) {
    const QList<uint> letters = text.toUcs4();
    if (letters.size() < 2) return QStringLiteral("{\\3c&HCD8B30&}") + text;
    constexpr int from[3] = {0xF2, 0x50, 0x9E}, to[3] = {0x30, 0x8B, 0xCD};
    QString out;
    for (qsizetype i = 0; i < letters.size(); ++i) {
        const double t = double(i) / double(letters.size() - 1);
        int c[3];
        for (int k = 0; k < 3; ++k) c[k] = int(qRound(from[k] + (to[k] - from[k]) * t));
        const QString hex = QStringLiteral("%1%2%3").arg(c[2], 2, 16, QLatin1Char('0'))
                                .arg(c[1], 2, 16, QLatin1Char('0')).arg(c[0], 2, 16, QLatin1Char('0')).toUpper();
        out += QStringLiteral("{\\3c&H") + hex + QStringLiteral("&}");
        out += QString::fromUcs4(reinterpret_cast<const char32_t *>(&letters[i]), 1);
    }
    return out;
}

// tied to a place in the picture, so it is cropped along with the picture
QString positioned(const DanmakuComment &c, double t, double fontScale, double allOpacity, QSizeF shown) {
    const QJsonArray a = QJsonDocument::fromJson(c.text.toUtf8()).array();
    if (a.size() < 5) return {};
    constexpr double kStageW = 672.0, kStageH = 438.0;
    const double zoom = qMin(kResX / kStageW, kResY / kStageH);
    const double offX = (kResX - kStageW * zoom) / 2.0, offY = (kResY - kStageH * zoom) / 2.0;
    const auto number = [&a](int i, double fallback) {
        const QJsonValue v = a.at(i);
        bool ok = v.isDouble();
        const double d = ok ? v.toDouble() : v.toString().toDouble(&ok);
        return ok && qIsFinite(d) ? qBound(-100000.0, d, 100000.0) : fallback;
    };
    const auto place = [&](int i, double fallback, bool vertical) {
        double d = number(i, fallback);
        const QJsonValue v = a.at(i);
        if ((d > 0 && d < 1) || (v.isString() && v.toString().contains(u'.') && d <= 1))
            d *= vertical ? kStageH : kStageW;
        return vertical ? (d * zoom + offY) / shown.height() : (d * zoom + offX) / shown.width();
    };

    QStringList lines;
    static const QRegularExpression lineBreak(QStringLiteral("/n|\n"));
    for (const QString &line : a.at(4).toVariant().toString().split(lineBreak)) lines << sanitize(line);
    if (lines.join(QString()).isEmpty()) return {};

    const double life = qBound(0.1, number(3, 4.5), 60.0);
    const double x0 = place(0, 0, false), y0 = place(1, 0, true);
    const double x1 = place(7, number(0, 0), false), y1 = place(8, number(1, 0), true);
    const int delay = int(number(10, 0)), moving = int(number(9, life * 1000));
    QString tags = qAbs(x0 - x1) < 0.5 && qAbs(y0 - y1) < 0.5
        ? QStringLiteral("\\pos(%1,%2)").arg(qRound(x0)).arg(qRound(y0))
        : QStringLiteral("\\move(%1,%2,%3,%4,%5,%6)").arg(qRound(x0)).arg(qRound(y0)).arg(qRound(x1))
              .arg(qRound(y1)).arg(delay).arg(delay + moving);
    if (const int z = int(number(5, 0))) tags += QStringLiteral("\\frz%1").arg(-z);
    if (const int y = int(number(6, 0))) tags += QStringLiteral("\\fry%1").arg(-y);
    if (const QString font = sanitize(a.at(12).toString()); !font.isEmpty()) tags += QStringLiteral("\\fn") + font;
    tags += QStringLiteral("\\fs%1").arg(qMax(1, int(qRound((c.fontSize > 0 ? c.fontSize : 25) * zoom * fontScale / shown.height()))));
    tags += colourTag(c.color);

    const QStringList alpha = a.at(2).toVariant().toString().split(u'-');
    const auto opacity = [](const QString &value, double fallback) {
        bool ok = false;
        const double d = value.toDouble(&ok);
        return ok ? qBound(0.0, d, 1.0) : fallback;
    };
    const double from = opacity(alpha.value(0), 1.0), to = opacity(alpha.value(1), from);
    const double all = qBound(0.0, allOpacity, 1.0);
    const int fromA = 255 - int(qRound(from * all * 255)), toA = 255 - int(qRound(to * all * 255));
    const int lifeMs = int(qRound(life * 1000));
    if (fromA != toA)
        tags += QStringLiteral("\\fade(%1,%2,%2,0,%3,%3,%3)").arg(fromA).arg(toA).arg(lifeMs);
    else if (fromA > 0)
        tags += QStringLiteral("\\alpha&H%1&").arg(QStringLiteral("%1").arg(fromA, 2, 16, QLatin1Char('0')).toUpper());
    if (a.at(11).toVariant().toString() == QLatin1String("false")) tags += QStringLiteral("\\bord0");

    return QStringLiteral("Dialogue: 2,%1,%2,Danmaku,,0,0,0,,{%3}%4")
        .arg(assTime(t), assTime(t + life), tags, lines.join(QStringLiteral("\\N")));
}

Layout layOut(const QList<DanmakuComment> &comments, const DanmakuOptions &opt, const QString &cacheKey) {
    const LaneGrid grid = gridOf(opt);
    const DanmakuAss::Kept rules = DanmakuAss::keep(comments, opt);
    int dropText = rules.dropText, dropScreen = 0, dropLane = 0;

    // the script's canvas grows by what the player cuts off, so the middle lays out as ever
    const int left = qRound(kResX * (1 / opt.shown.width() - 1) / 2), above = qRound(kResY * (1 / opt.shown.height() - 1) / 2);
    std::vector<Lane> lanes(grid.count), reverseLanes(grid.count), topLanes(grid.count), bottomLanes(grid.count);
    Crowd crowd(opt.atOnce);
    QList<std::pair<int, QString>> placed;
    placed.reserve(rules.rows.size());

    for (const int row : rules.rows) {
        const DanmakuComment &c = comments.at(row);
        const double t = c.timeMs / 1000.0;
        // a picture made of positioned comments shows whole, so they are not counted
        if (c.mode == 7) {
            DanmakuComment positionedComment = c;
            if (opt.blockColour) positionedComment.color = 0xFFFFFFu;
            const QString event = positioned(positionedComment, t, grid.fontPx / kBaseFont, opt.opacityPct / 100.0, opt.shown);
            if (event.isEmpty()) ++dropText;
            else placed.append({row, event});
            continue;
        }

        const QString text = sanitize(c.text);
        const double sizeRatio = qBound(0.5, (c.fontSize > 0 ? c.fontSize : 25) / 25.0, 2.0);
        const double glyphPx = grid.fontPx * sizeRatio, w = textWidth(text, glyphPx);
        const bool scrolling = c.mode <= 3 || c.mode == 6;
        const double secs = scrolling ? grid.scrollSecs : kStaticSecs;
        if (!crowd.hasRoom(t, secs)) { ++dropScreen; continue; }

        const auto gap = [&](const Line &line) {
            return scrolling ? grid.scrollSecs * qMax(line.width / (kResX + line.width), w / (kResX + w)) : kStaticSecs;
        };
        std::vector<Lane> &pool = c.mode == 6 ? reverseLanes : scrolling ? lanes : c.mode == 5 ? topLanes : bottomLanes;
        const int span = sizeRatio > 1.15 ? 2 : 1;
        int lane = 0;
        while (lane + span <= grid.count
               && !std::all_of(pool.begin() + lane, pool.begin() + lane + span, [&](const Lane &one) { return fits(one, t, gap); })) ++lane;
        if (lane + span > grid.count) { ++dropLane; continue; }
        for (int k = lane; k < lane + span; ++k) pool[k].insert(from(pool[k], t), {t, w});
        crowd.add(t, secs);

        const bool colorful = c.colorful && !opt.blockColour;
        QString tags = opt.blockColour ? QString() : colourTag(c.color);
        if (qAbs(sizeRatio - 1.0) > 0.001)
            tags += QStringLiteral("\\fs%1").arg(qMax(1, int(qRound(glyphPx))));
        if (c.attr & 4) tags += QStringLiteral("\\b1");
        if (colorful) tags += QStringLiteral("\\1c&HFFFFFF&\\bord2");
        const QString body = colorful ? gradientText(text) : text;
        if (scrolling) {
            const int fromX = c.mode == 6 ? -int(qRound(w)) : kResX;
            const int toX   = c.mode == 6 ? kResX : -int(qRound(w));
            placed.append({row, QStringLiteral("Dialogue: 0,%1,%2,Danmaku,,0,0,0,,{%3\\move(%4,%5,%6,%5)}%7")
                .arg(assTime(t), assTime(t + secs), tags)
                .arg(left + fromX).arg(above + kTopMargin + lane * grid.height).arg(left + toX).arg(body)});
        } else {
            const bool top = c.mode == 5;
            placed.append({row, QStringLiteral("Dialogue: 1,%1,%2,Danmaku,,0,0,0,,{%3\\an%4\\pos(%5,%6)}%7")
                .arg(assTime(t), assTime(t + secs), tags).arg(top ? 8 : 2).arg(left + kResX / 2)
                .arg(above + kTopMargin + (top ? lane : grid.count - lane) * grid.height).arg(body)});
        }
    }

    std::stable_sort(placed.begin(), placed.end(), [&comments](const auto &a, const auto &b) {
        return comments.at(a.first).timeMs < comments.at(b.first).timeMs;
    });
    Layout out;
    out.laidOut = true;
    for (const auto &[row, event] : std::as_const(placed)) {
        out.rows << row;
        out.events << event;
    }
    const QString dropped = QStringLiteral("drop{mode=%1,text=%2,dup=%3,likes=%4,level=%5,word=%6,screen=%7,lane=%8}")
                                .arg(rules.dropMode).arg(dropText).arg(rules.dropDup).arg(rules.dropLikes)
                                .arg(rules.dropLevel).arg(rules.dropWord).arg(dropScreen).arg(dropLane);
    if (!placed.isEmpty())
        logInfo() << "Danmaku" << cacheKey << "raw" << comments.size() << "kept" << placed.size() << dropped
               << "lanes" << grid.count << "font" << int(grid.fontPx);
    else
        logInfo() << "Danmaku" << cacheKey << "none of the" << comments.size() << "comments is left to show:" << dropped;
    return out;
}

// mpv treats lines with \move or \pos as signs, so sub-pos never moves the comments
QString assDocument(const QStringList &events, const DanmakuOptions &opt, double fontPx) {
    const int alpha = qBound(0, 255 - int(qRound(opt.opacityPct / 100.0 * 255.0)), 255);
    const QString alphaHex = QStringLiteral("%1").arg(alpha, 2, 16, QLatin1Char('0')).toUpper();
    // not arg(), which reads a placeholder before a digit as one two-digit number
    const QString textColour    = QLatin1String("&H") + alphaHex + QLatin1String("FFFFFF");
    const QString outlineColour = QLatin1String("&H") + alphaHex + QLatin1String("000000");

    QString out;
    out.reserve(events.size() * 80 + 1024);
    out += QStringLiteral(
        "[Script Info]\n"
        "ScriptType: v4.00+\n"
        "PlayResX: %1\n"
        "PlayResY: %2\n"
        "WrapStyle: 2\n"
        "ScaledBorderAndShadow: yes\n"
        "YCbCr Matrix: None\n\n"
        "[V4+ Styles]\n"
        "Format: Name, Fontname, Fontsize, PrimaryColour, SecondaryColour, OutlineColour, "
        "BackColour, Bold, Italic, Underline, StrikeOut, ScaleX, ScaleY, Spacing, Angle, "
        "BorderStyle, Outline, Shadow, Alignment, MarginL, MarginR, MarginV, Encoding\n"
        "Style: Danmaku,%3,%4,%5,%5,%6,%6,%7,0,0,0,100,100,0,0,1,%8,%9,7,0,0,0,1\n\n"
        "[Events]\n"
        "Format: Layer, Start, End, Style, Name, MarginL, MarginR, MarginV, Effect, Text\n")
        .arg(qRound(kResX / opt.shown.width())).arg(qRound(kResY / opt.shown.height())).arg(opt.font).arg(qMax(1, int(qRound(fontPx))))
        .arg(textColour).arg(outlineColour)
        .arg(opt.bold ? -1 : 0)
        .arg(opt.outline == 0 ? 0 : 1)
        .arg(opt.outline == 2 ? 1 : 0);
    out += events.join(QLatin1Char('\n'));
    out += QLatin1Char('\n');
    return out;
}

}

int DanmakuAss::areaPct(const DanmakuOptions &o) {
    return o.avoidSubs ? qMin(o.areaPct, kClearOfSubsPct[o.subtitlesRaised][qBound(0, o.subtitlesShown, 2)]) : o.areaPct;
}

int DanmakuAss::room(const DanmakuOptions &o) {
    const LaneGrid grid = gridOf(o);
    return qRound(grid.count * (1 + kResX / (8 * grid.fontPx)));
}

QString DanmakuAss::shownText(const DanmakuComment &c) {
    // a positioned comment's text is a JSON array; its fifth field is what shows
    return c.mode == 7 ? QJsonDocument::fromJson(c.text.toUtf8()).array().at(4).toVariant().toString() : c.text;
}

QList<DanmakuComment> DanmakuAss::simplified(QList<DanmakuComment> comments) {
    for (DanmakuComment &c : comments) {
        if (c.mode != 7) {
            c.text = Hans::fold(c.text);
            continue;
        }
        // its other fields name fonts and such, which keep their own characters
        QJsonArray fields = QJsonDocument::fromJson(c.text.toUtf8()).array();
        if (fields.size() <= 4 || !fields.at(4).isString()) continue;
        const QString shown = fields.at(4).toString(), folded = Hans::fold(shown);
        if (folded == shown) continue;
        fields[4] = folded;
        c.text = QString::fromUtf8(QJsonDocument(fields).toJson(QJsonDocument::Compact));
    }
    return comments;
}

DanmakuAss::Kept DanmakuAss::keep(const QList<DanmakuComment> &comments, const DanmakuOptions &opt) {
    Kept out;
    QStringList words;
    QList<QRegularExpression> patterns;
    for (const QString &entry : opt.blockWords) {
        if (entry.size() > 2 && entry.startsWith(u'/') && entry.endsWith(u'/')) {
            const QRegularExpression pattern(Hans::fold(entry.mid(1, entry.size() - 2)), QRegularExpression::CaseInsensitiveOption);
            if (pattern.isValid()) patterns << pattern;
            else logWarn() << "Danmaku" << "skipping a block pattern that does not compile:" << entry;
        } else {
            words << Hans::fold(entry);
        }
    }
    // a word blocks its comment in either script
    const auto blocked = [&words, &patterns](const QString &shown) {
        if (words.isEmpty() && patterns.isEmpty()) return false;
        const QString text = Hans::fold(shown);
        return std::any_of(words.cbegin(), words.cend(), [&text](const QString &word) { return text.contains(word, Qt::CaseInsensitive); })
            || std::any_of(patterns.cbegin(), patterns.cend(), [&text](const QRegularExpression &pattern) { return pattern.match(text).hasMatch(); });
    };

    // repeats compare the cleaned text, or all fields of a positioned comment
    QHash<int, QString> texts;
    for (int i = 0; i < comments.size(); ++i) {
        const DanmakuComment &c = comments.at(i);
        if (c.mode < 1 || c.mode > 7 || c.pool == 2) { ++out.dropMode; continue; }
        const bool scrolling = c.mode <= 3 || c.mode == 6;
        if ((scrolling && opt.blockScroll) || (c.mode == 5 && opt.blockTop)
            || (c.mode == 4 && opt.blockBottom) || (c.mode == 7 && opt.blockSpecial)) { ++out.dropMode; continue; }
        const QString text = c.mode == 7 ? c.text : sanitize(c.text);
        const QString shown = c.mode == 7 ? shownText(c) : text;
        if (shown.isEmpty() || (c.mode != 7 && text.size() > kMaxTextLen)) { ++out.dropText; continue; }
        if (c.likes >= 0 && c.likes < opt.minLikes[size_t(c.site)]) { ++out.dropLikes; continue; }
        if (c.weight > 0 && c.weight < opt.minWeight) { ++out.dropLevel; continue; }
        // as the list and Settings name it, before the characters ASS reserves are replaced
        if (blocked(shownText(c).simplified())) { ++out.dropWord; continue; }
        out.rows.append(i);
        // keyed by part, so a comment that two sites have alike shows twice
        if (opt.blockRepeat) texts.insert(i, QString::number(c.part) + QLatin1Char(' ') + text);
    }
    std::stable_sort(out.rows.begin(), out.rows.end(), [&comments](int a, int b) {
        const DanmakuComment &one = comments.at(a), &other = comments.at(b);
        return rankOf(one) != rankOf(other) ? rankOf(one) > rankOf(other) : one.timeMs < other.timeMs;
    });

    if (opt.blockRepeat) {
        QHash<QString, QList<int>> shownAt;
        out.dropDup = int(out.rows.removeIf([&](int row) {
            const int time = comments.at(row).timeMs;
            QList<int> &times = shownAt[texts.value(row)];
            const auto near = std::upper_bound(times.begin(), times.end(), time - kRepeatWindowMs);
            if (near != times.end() && *near - time < kRepeatWindowMs) return true;
            times.insert(near, time);
            return false;
        }));
    }
    return out;
}

// emptied at once so no row points past the new comments; refilled once a view shows
void DanmakuList::setComments(const QList<DanmakuComment> &comments) {
    beginResetModel();
    m_comments = comments;
    m_texts.clear();
    m_searchTexts.clear();
    m_hidden = QList<bool>(comments.size(), false);
    m_hiddenCount = 0;
    m_rows.clear();
    endResetModel();
    emit countChanged();
    rebuild();
}

void DanmakuList::setDrawn(const QList<int> &rows, qsizetype of) {
    if (of != m_comments.size()) return;
    QList<bool> hidden(of, true);
    for (const int row : rows) hidden[row] = false;
    if (hidden == m_hidden) return;
    m_hidden = std::move(hidden);
    m_hiddenCount = int(of - rows.size());
    emit countChanged();
    rebuild();
}

void DanmakuList::setActive(bool active) {
    if (m_active == active) return;
    m_active = active;
    if (m_active && m_stale) rebuild();
}

void DanmakuList::setShown(QObject *view, bool shown) {
    if (shown) m_views.insert(view);
    else m_views.remove(view);
    setActive(!m_views.isEmpty());
}

void DanmakuList::setQuery(const QString &query) {
    if (m_query == query) return;
    m_query = query;
    emit queryChanged();
    rebuild();
}

void DanmakuList::setShowHidden(bool show) {
    if (m_showHidden == show) return;
    m_showHidden = show;
    emit showHiddenChanged();
    rebuild();
}

void DanmakuList::setByLikes(bool byLikes) {
    if (m_byLikes == byLikes) return;
    m_byLikes = byLikes;
    emit byLikesChanged();
    rebuild();
}

void DanmakuList::rebuild() {
    if (!m_active) {
        m_stale = true;
        return;
    }
    m_stale = false;
    beginResetModel();
    if (m_texts.size() != m_comments.size()) {
        m_texts.reserve(m_comments.size());
        m_searchTexts.clear();
        for (const DanmakuComment &c : std::as_const(m_comments)) {
            m_texts.append(DanmakuAss::shownText(c).simplified());
            m_searchTexts.append(Hans::fold(m_texts.constLast()));
        }
    }
    const QString query = Hans::fold(m_query.trimmed());
    QRegularExpression pattern;
    if (query.size() > 2 && query.startsWith(u'/') && query.endsWith(u'/'))
        pattern = QRegularExpression(query.mid(1, query.size() - 2), QRegularExpression::CaseInsensitiveOption);
    const bool byPattern = !pattern.pattern().isEmpty() && pattern.isValid();
    m_rows.clear();
    for (int i = 0; i < m_comments.size(); ++i) {
        if (m_hidden.at(i) && !m_showHidden) continue;
        if (!query.isEmpty() && !(byPattern ? pattern.match(m_searchTexts.at(i)).hasMatch()
                                            : m_searchTexts.at(i).contains(query, Qt::CaseInsensitive)))
            continue;
        m_rows.append(i);
    }
    std::stable_sort(m_rows.begin(), m_rows.end(), [this](int a, int b) {
        const DanmakuComment &one = m_comments.at(a), &other = m_comments.at(b);
        return m_byLikes && one.likes != other.likes ? one.likes > other.likes : one.timeMs < other.timeMs;
    });
    endResetModel();
    emit countChanged();
}

int DanmakuList::rowAt(double seconds) const {
    if (m_byLikes || m_rows.isEmpty()) return -1;
    const int ms = int(seconds * 1000);
    const auto at = std::lower_bound(m_rows.cbegin(), m_rows.cend(), ms,
                                     [this](int row, int time) { return m_comments.at(row).timeMs < time; });
    return int(at - m_rows.cbegin());
}

double DanmakuList::timeAt(int row) const {
    return row >= 0 && row < m_rows.size() ? m_comments.at(m_rows.at(row)).timeMs / 1000.0 : -1;
}

QVariant DanmakuList::data(const QModelIndex &index, int role) const {
    if (!index.isValid() || index.row() >= m_rows.size()) return {};
    const int row = m_rows.at(index.row());
    const DanmakuComment &c = m_comments.at(row);
    switch (role) {
    case TimeRole:   return c.timeMs / 1000.0;
    case TextRole:   return m_texts.at(row);
    case ColorRole:  return QColor(QRgb(c.color));
    case LikesRole:  return c.likes;
    case HiddenRole: return m_hidden.at(row);
    default:         return {};
    }
}

QHash<int, QByteArray> DanmakuList::roleNames() const {
    return {{TimeRole, "time"}, {TextRole, "text"}, {ColorRole, "colour"}, {LikesRole, "likes"}, {HiddenRole, "hidden"}};
}

DanmakuAss::Written DanmakuAss::writeFile(const QList<DanmakuComment> &comments, const QString &cacheKey,
                                          const DanmakuOptions &opt, const QString &outDir, bool keepEmpty) {
    Written out;
    out.of = comments.size();
    if (comments.isEmpty() || outDir.isEmpty()) return out;
    QDir().mkpath(outDir);

    const bool positionedComments = std::any_of(comments.cbegin(), comments.cend(),
                                                [](const DanmakuComment &c) { return c.mode == 7; });
    const QByteArray fingerprint = layoutFingerprint(opt, int(comments.size()), positionedComments);
    Layout layout;
    {
        QMutexLocker lock(&g_layoutMutex);
        if (g_layout.key == cacheKey && g_layout.fingerprint == fingerprint) layout = g_layout;
    }
    if (!layout.laidOut) {
        layout = layOut(comments, opt, cacheKey);
        layout.key = cacheKey;
        layout.fingerprint = fingerprint;
        QMutexLocker lock(&g_layoutMutex);
        g_layout = layout;
    }
    out.rows = layout.rows;
    if (layout.events.isEmpty() && !keepEmpty) return out;

    const QString path = QStringLiteral("%1/danmaku_%2.ass").arg(outDir, cacheKey);
    QSaveFile file(path);
    if (!file.open(QIODevice::WriteOnly)) {
        logWarn() << "Danmaku" << "Could not write" << path;
        return out;
    }
    file.write("\xEF\xBB\xBF");
    file.write(assDocument(layout.events, opt, gridOf(opt).fontPx).toUtf8());
    if (file.commit()) out.path = path;
    else logWarn() << "Danmaku" << "Could not commit" << path;
    return out;
}

// what a kept file calls the site that counted its likes
static const QStringList kSiteNames{{}, QStringLiteral("bilibili"), QStringLiteral("tencent"), QStringLiteral("iqiyi"), QStringLiteral("mango"),
                                    QStringLiteral("youku"), QStringLiteral("acfun"), QStringLiteral("douyin"), QStringLiteral("sohu")};

QByteArray DanmakuAss::toXml(const QList<DanmakuComment> &comments) {
    static const QRegularExpression notXml(QStringLiteral("[\\x00-\\x08\\x0B\\x0C\\x0E-\\x1F]"));
    const DanmakuSite site = comments.isEmpty() ? DanmakuSite::None : comments.first().site;
    QByteArray out = "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n<i";
    if (site != DanmakuSite::None) out += " site=\"" + kSiteNames.at(int(site)).toUtf8() + '"';
    out += ">\n";
    for (const DanmakuComment &c : comments) {
        out += QStringLiteral("<d p=\"%1,%2,%3,%4,0,%5,0,0,%6\"")
                   .arg(c.timeMs / 1000.0, 0, 'f', 3).arg(c.mode).arg(c.fontSize).arg(c.color)
                   .arg(c.pool).arg(c.weight).toUtf8();
        if (c.likes >= 0) out += " likes=\"" + QByteArray::number(c.likes) + '"';
        if (c.attr) out += " attr=\"" + QByteArray::number(c.attr) + '"';
        if (c.colorful) out += " colorful=\"1\"";
        out += '>' + QString(c.text).remove(notXml).toHtmlEscaped().toUtf8() + "</d>\n";
    }
    out += "</i>\n";
    return out;
}

QList<DanmakuComment> DanmakuAss::fromXml(const QByteArray &xml) {
    QList<DanmakuComment> out;
    if (!xml.contains("<d ")) return out;
    static const QRegularExpression entry(
        QStringLiteral(R"RX(<d([^>]*)\bp="([^"]*)"([^>]*)>(.*?)</d>)RX"),
        QRegularExpression::DotMatchesEverythingOption);
    static const QRegularExpression siteRe(QStringLiteral(R"RX(<i\b[^>]*\bsite="(\w+)")RX"));
    static const QRegularExpression likesRe(QStringLiteral(R"RX(\blikes="(\d+)")RX"));
    static const QRegularExpression attrRe(QStringLiteral(R"RX(\battr="(\d+)")RX"));
    static const QRegularExpression colorfulRe(QStringLiteral(R"RX(\bcolorful="1")RX"));
    const QString text = QString::fromUtf8(xml);
    const auto site = DanmakuSite(qMax(0, int(kSiteNames.indexOf(siteRe.match(text).captured(1)))));
    auto it = entry.globalMatch(text);
    while (it.hasNext()) {
        const auto match = it.next();
        const auto fields = match.captured(2).split(QLatin1Char(','));
        if (fields.size() < 5) continue;
        const QString extras = match.captured(1) + match.captured(3);
        // rejects NaN, negatives and times past int milliseconds, where the cast is undefined
        const double seconds = fields.at(0).toDouble();
        if (!(seconds >= 0 && seconds <= std::numeric_limits<int>::max() / 1000.0)) continue;
        DanmakuComment comment;
        comment.timeMs   = int(seconds * 1000.0);
        comment.mode     = fields.at(1).toInt();
        comment.fontSize = fields.at(2).toInt();
        comment.color    = quint32(fields.at(3).toUInt()) & 0xFFFFFFu;
        comment.pool     = fields.size() > 5 ? fields.at(5).toInt() : 0;
        comment.weight   = fields.size() > 8 ? qMax(0, fields.at(8).toInt()) : 0;
        comment.site     = site;
        if (const auto likes = likesRe.match(extras); likes.hasMatch()) comment.likes = likes.captured(1).toInt();
        comment.attr     = attrRe.match(extras).captured(1).toInt();
        comment.colorful = colorfulRe.match(extras).hasMatch();
        comment.text     = Html::decoded(match.captured(4));
        if (comment.fontSize <= 0) comment.fontSize = 25;
        if (!comment.text.isEmpty()) out.append(std::move(comment));
    }
    return out;
}

QList<DanmakuComment> DanmakuAss::fromVideoFile(const QString &path, const QString &ffmpeg, const QString &cacheDir) {
    const QFileInfo info(path);
    if (!info.isFile() || ffmpeg.isEmpty()) return {};
    const QByteArray version = info.absoluteFilePath().toUtf8() + '|' + QByteArray::number(info.size())
                               + '|' + QByteArray::number(info.lastModified().toMSecsSinceEpoch());
    QDir().mkpath(cacheDir);
    const QString cached = cacheDir + QLatin1Char('/')
                           + QString::fromLatin1(QCryptographicHash::hash(version, QCryptographicHash::Md5).toHex())
                           + QStringLiteral(".xml");
    QString kept = cached;
    if (!QFile::exists(cached)) {
        // two can read one video at once; ffmpeg dumps the attachment but complains of no output
        const QString part = cached + QLatin1Char('.') + QUuid::createUuid().toString(QUuid::Id128);
        QProcess dump;
        dump.start(ffmpeg, {QStringLiteral("-hide_banner"), QStringLiteral("-v"), QStringLiteral("error"), QStringLiteral("-y"),
                            QStringLiteral("-dump_attachment:m:filename:danmaku.xml"), QDir::toNativeSeparators(part),
                            QStringLiteral("-i"), QDir::toNativeSeparators(info.absoluteFilePath())});
        if (!Platform::runToEnd(dump, 20000)) {
            QFile::remove(part);
            return {};
        }
        if (!QFile::rename(part, cached)) {
            // the other was first, or a scanner holds it
            if (QFile::exists(part)) kept = part;
            else if (QFile none(cached); none.open(QIODevice::NewOnly)) none.close();
        }
    }
    QFile file(kept);
    if (!file.open(QIODevice::ReadOnly)) return {};
    const QList<DanmakuComment> comments = fromXml(file.readAll());
    if (kept != cached) file.remove();
    if (!comments.isEmpty())
        logInfo() << "Danmaku" << comments.size() << "comments kept in" << info.fileName();
    return comments;
}

void DanmakuAss::pruneCache(const QString &cacheDir, int maxAgeDays) {
    constexpr int kMaxFiles = 100;
    QDir dir(cacheDir);
    if (!dir.exists()) return;
    const auto files = dir.entryInfoList(QDir::Files, QDir::Time);
    const QDateTime cutoff = QDateTime::currentDateTime().addDays(-maxAgeDays);
    int kept = 0;
    for (const QFileInfo &fi : files) {
        if (++kept > kMaxFiles || (maxAgeDays > 0 && fi.lastModified() < cutoff))
            QFile::remove(fi.absoluteFilePath());
    }
}

namespace {

QMutex         g_optionsMutex;
DanmakuOptions g_options;

}

DanmakuOptions DanmakuOptions::current() {
    QMutexLocker lock(&g_optionsMutex);
    return g_options;
}

void DanmakuOptions::set(const DanmakuOptions &options) {
    QMutexLocker lock(&g_optionsMutex);
    g_options = options;
}
