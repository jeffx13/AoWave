#include "media/player/cues.h"
#include "media/player/tracks.h"
#include "system/platform.h"
#include <QHash>
#include <QRegularExpression>
#include <QStringConverter>
#include <QStringList>
#include <algorithm>
#include <array>
#include <cmath>

namespace {

// each language's commonest characters, which wrongly decoded text hardly ever holds
constexpr QStringView kCommonChinese =
    u"的一是不了在人有我他这个们中来上大为和国地到以说时要就出会可也你对生能而子那得于着下自之年过发后作里用道行所然家种事成方"
    u"多经么去法学如都同现当没动面起看定天分还进好小部其些主样理心她本前开但因只从想实日吗吧呢啊它什知真很快走给问谁让话听见爱别"
    u"等叫找死钱這個們來為國說時會對過發後裡裏種經麼學現當沒動還進樣開從實嗎給問誰讓話聽見愛別錢點幾";
constexpr QStringView kCommonKorean =
    u"이다는을가에의고지은하를도로나니어아기사리시대해인한서자만있그수것들게정라과일보제요안네왜뭐야내거면우구당없했습난너어떻말좋";

struct Alphabet { const char *languages, *charset; };
constexpr Alphabet kCharsets[] = {
    {"ru uk bg mk be", "windows-1251"}, {"el", "windows-1253"}, {"tr", "windows-1254"}, {"he", "windows-1255"}, {"ar fa ur", "windows-1256"},
    {"lv lt et", "windows-1257"}, {"vi", "windows-1258"}, {"th", "windows-874"}, {"pl cs sk hu ro hr sl bs sq", "windows-1250"},
};

QString decoded(const QByteArray &bytes, const char *charset) {
    QStringDecoder decoder(charset, QStringConverter::Flag::Stateless);
    return decoder.isValid() ? QString(decoder(bytes)) : QString();
}

// how much a text looks like Chinese, Japanese or Korean speech, from 0 to 1
double sense(const QString &text) {
    int counted = 0, common = 0, bad = 0;
    for (const QChar c : text) {
        const char16_t u = c.unicode();
        if (u < 0x80) {
            if (u < 0x20 && u != '\n' && u != '\r' && u != '\t') ++bad;
            continue;
        }
        if ((u >= 0x2010 && u <= 0x2027) || (u >= 0x3000 && u <= 0x301F) || (u >= 0xFF01 && u <= 0xFF5E) || u == 0x30FB || u == 0x266A)
            continue;
        ++counted;
        if ((u >= 0x3041 && u <= 0x3096) || (u >= 0x30A1 && u <= 0x30FC)) ++common;
        else if (u >= 0xAC00 && u <= 0xD7A3) common += kCommonKorean.contains(c);
        else if (u >= 0x4E00 && u <= 0x9FFF) common += kCommonChinese.contains(c);
        else ++bad;
    }
    return counted == 0 ? 0 : (common - 3.0 * bad) / counted;
}

const char *singleByteCharset(const QByteArray &bytes, const QString &lang) {
    for (const Alphabet &entry : kCharsets)
        if (QString::fromLatin1(entry.languages).split(QLatin1Char(' ')).contains(lang)) return entry.charset;
    qsizetype high = 0, letters = 0;
    for (const char byte : bytes) {
        const auto b = uchar(byte);
        high += b >= 0xC0;
        letters += b >= 0xC0 || ((b | 0x20) >= 'a' && (b | 0x20) <= 'z');
    }
    // an alphabet of its own fills whole words, an accent only a letter of one
    return high * 2 > letters ? "windows-1251" : lang == QLatin1String("sr") ? "windows-1250" : "windows-1252";
}

const QRegularExpression &timing() {
    static const QRegularExpression re(QStringLiteral(
        R"(^\s*(?:(\d+)\s*:\s*)?(\d{1,2})\s*:\s*(\d{1,2})(?:\s*[,.:]\s*(\d{1,3}))?\s*-{1,2}>\s*)"
        R"((?:(\d+)\s*:\s*)?(\d{1,2})\s*:\s*(\d{1,2})(?:\s*[,.:]\s*(\d{1,3}))?(.*)$)"));
    return re;
}

double seconds(QStringView hours, QStringView minutes, QStringView secs, QStringView fraction) {
    const double part = fraction.isEmpty() ? 0 : fraction.toInt() / std::pow(10.0, double(fraction.size()));
    return hours.toInt() * 3600.0 + minutes.toInt() * 60.0 + secs.toInt() + part;
}

// the end of the tag here, -1 if none, as speech can stand between brackets too
qsizetype tagEnd(QStringView text, qsizetype from) {
    static const QRegularExpression tag(QStringLiteral(
        R"(<(?:/[a-z]\w*|[a-z]\w*\s[^<>]*=[^<>]*|(?:v|lang)(?:\.\S*)?\s[^<>]*|\d+:[\d:.]+)"
        R"(|(?:[abcipsuv]|em|strong|font|lang|ruby|rt|br|span|div|center|big|small)(?:\.[^\s<>]*)?\s*/?)\s*>)"),
        QRegularExpression::CaseInsensitiveOption);
    const auto match = tag.matchView(text, from, QRegularExpression::NormalMatch, QRegularExpression::AnchorAtOffsetMatchOption);
    return match.hasMatch() ? match.capturedEnd() - 1 : -1;
}

// a styled file has tags in braces only
void takeText(QStringView raw, bool styled, Cue &cue) {
    static const QHash<QString, QString> entities{
        {"amp", "&"}, {"lt", "<"}, {"gt", ">"}, {"quot", "\""}, {"apos", "'"}, {"#39", "'"}, {"nbsp", QChar(0xA0)},
        {"lrm", QChar(0x200E)}, {"rlm", QChar(0x200F)}};
    // some sites put direction marks before every line, but only right-to-left text needs them
    const bool rightToLeft = std::any_of(raw.cbegin(), raw.cend(), [](QChar c) {
        return c.isLetter() && (c.direction() == QChar::DirR || c.direction() == QChar::DirAL);
    });
    const auto unseen = [&](QChar c) {
        const char16_t u = c.unicode();
        return u == 0 || u == 0xFEFF || u == 0x200B
               || (!rightToLeft && (u == 0x200E || u == 0x200F || (u >= 0x202A && u <= 0x202E) || (u >= 0x2066 && u <= 0x2069)));
    };
    QString &out = cue.text;
    int italicFrom = -1;
    const auto italic = [&](bool on) {
        if (on && italicFrom < 0) italicFrom = int(out.size());
        if (!on && italicFrom >= 0) {
            if (out.size() > italicFrom) cue.italics.append({italicFrom, int(out.size()) - italicFrom});
            italicFrom = -1;
        }
    };
    const auto newLine = [&] {
        while (out.endsWith(QLatin1Char(' '))) out.chop(1);
        if (!out.isEmpty() && !out.endsWith(QLatin1Char('\n'))) out += QLatin1Char('\n');
    };
    for (qsizetype i = 0; i < raw.size(); ++i) {
        const QChar c = raw[i];
        const QChar next = i + 1 < raw.size() ? raw[i + 1] : QChar();
        if (c == QLatin1Char('{') && (styled || next == QLatin1Char('\\'))) {
            const qsizetype end = raw.indexOf(QLatin1Char('}'), i);
            if (end < 0) break;
            const QStringView tags = raw.sliced(i, end - i);
            static const QRegularExpression style(QStringLiteral(R"(\\(?:i(\d)|an([1-9])|a(\d+)|(r)))"));
            for (const auto &tag : style.globalMatchView(tags)) {
                if (!tag.capturedView(1).isEmpty()) italic(tag.capturedView(1).toInt() != 0);
                else if (!tag.capturedView(2).isEmpty()) cue.top = tag.capturedView(2).toInt() >= 7;
                else if (!tag.capturedView(3).isEmpty()) cue.top = (tag.capturedView(3).toInt() & 4) != 0;
                else italic(false);
            }
            i = end;
        } else if (const qsizetype closed = !styled && c == QLatin1Char('<') ? tagEnd(raw, i) : -1; closed >= 0) {
            const QStringView tag = raw.sliced(i + 1, closed - i - 1);
            if (tag == u"i" || tag == u"I" || tag == u"em" || tag.startsWith(u"i.")) italic(true);
            else if (tag == u"/i" || tag == u"/I" || tag == u"/em") italic(false);
            else if (tag.startsWith(u"br", Qt::CaseInsensitive)) newLine();
            i = closed;
            // how the word before is read, which would run into it
            if (tag == u"rt" || tag.startsWith(u"rt.")) {
                const qsizetype over = raw.indexOf(QLatin1String("</"), closed);
                i = (over < 0 ? raw.size() : over) - 1;
            }
        } else if (!styled && c == QLatin1Char('&')) {
            const qsizetype end = raw.indexOf(QLatin1Char(';'), i);
            const QString word = end > i && end - i < 6 ? entities.value(raw.sliced(i + 1, end - i - 1).toString()) : QString();
            out += word.isEmpty() ? QString(c) : word;
            if (!word.isEmpty()) i = end;
        } else if (c == QLatin1Char('\\') && (next == QLatin1Char('N') || next == QLatin1Char('n') || next == QLatin1Char('h'))) {
            if (next == QLatin1Char('N') || (next == QLatin1Char('n') && !styled)) newLine();
            else if (next == QLatin1Char('h')) out += QChar(0xA0);
            else if (!out.isEmpty() && !out.back().isSpace()) out += QLatin1Char(' ');
            ++i;
        } else if (c == QLatin1Char('\n')) {
            newLine();
        } else if (c.isSpace() && c != QChar(0xA0) && c != QChar(0x3000)) {
            if (!out.isEmpty() && !out.back().isSpace()) out += QLatin1Char(' ');
        } else if (!unseen(c)) {
            out += c;
        }
    }
    italic(false);
    while (!out.isEmpty() && out.back().isSpace()) out.chop(1);
    for (auto &[from, length] : cue.italics) length = qMin(length, int(out.size()) - from);
    cue.italics.removeIf([](const std::pair<int, int> &part) { return part.second <= 0; });
}

QList<Cue> parseTimed(const QStringList &lines, bool webVtt) {
    QList<Cue> cues;
    QStringList words;
    bool open = false;
    const auto finish = [&] {
        if (!open) return;
        takeText(words.join(QLatin1Char('\n')), false, cues.last());
        words.clear();
        open = false;
    };
    static const QRegularExpression number(QStringLiteral(R"(^\s*\d+\s*$)"));
    static const QRegularExpression line(QStringLiteral(R"(\bline:(-?\d+(?:\.\d+)?)(%?))"));
    for (qsizetype i = 0; i < lines.size(); ++i) {
        const auto match = timing().matchView(lines[i]);
        if (!match.hasMatch()) {
            // a blank line ends a WebVTT cue, while SubRip files in the wild have some within one
            if (webVtt && lines[i].trimmed().isEmpty()) finish();
            else if (open) words << lines[i];
            continue;
        }
        if (!words.isEmpty() && number.match(words.last()).hasMatch()) words.removeLast();
        finish();
        Cue cue;
        cue.start = seconds(match.capturedView(1), match.capturedView(2), match.capturedView(3), match.capturedView(4));
        cue.end = seconds(match.capturedView(5), match.capturedView(6), match.capturedView(7), match.capturedView(8));
        if (const auto place = line.matchView(match.capturedView(9)); place.hasMatch()) {
            const double at = place.capturedView(1).toDouble();
            cue.top = place.capturedView(2).isEmpty() ? at >= 0 && at < 5 : at < 40;
        }
        cues << cue;
        open = true;
    }
    finish();
    return cues;
}

struct Columns {
    QStringList names;
    qsizetype of(const char *name) const { return names.indexOf(QLatin1String(name)); }
    // the last column holds the commas of its text
    QList<QStringView> split(QStringView row) const {
        QList<QStringView> fields;
        while (fields.size() + 1 < names.size()) {
            const qsizetype comma = row.indexOf(QLatin1Char(','));
            if (comma < 0) break;
            fields << row.first(comma).trimmed();
            row = row.sliced(comma + 1);
        }
        return fields << row;
    }
};

QList<Cue> parseStyled(const QStringList &lines, QByteArray &signsOut) {
    static const QRegularExpression placed(QStringLiteral(R"(\\(?:pos|move|org|i?clip|p[1-9]|[kK][fot]?\d))"));
    static const QRegularExpression aligned(QStringLiteral(R"(\\(?:an([1-9])|a(\d+)))"));
    const auto columnsOf = [](QStringView row) {
        Columns columns;
        for (const QStringView name : row.split(QLatin1Char(','))) columns.names << name.trimmed().toString().toLower();
        return columns;
    };
    QList<Cue> cues;
    QStringList head, placedLines;
    QString section, eventFormat;
    QHash<QString, bool> bottom;
    Columns styles, events;
    bool oldStyles = false;
    for (const QString &line : lines) {
        const QStringView row = QStringView(line).trimmed();
        if (row.startsWith(QLatin1Char('['))) section = row.toString().toLower();
        if (section != QLatin1String("[events]")) {
            if (!section.startsWith(QLatin1String("[aegisub"))) head << line;
            if (section.contains(QLatin1String("styles"))) {
                oldStyles = section == QLatin1String("[v4 styles]");
                if (row.startsWith(u"Format:")) styles = columnsOf(row.sliced(7));
                else if (row.startsWith(u"Style:")) {
                    const QList<QStringView> fields = styles.split(row.sliced(6));
                    const int alignment = fields.value(styles.of("alignment")).toInt();
                    QString name = fields.value(styles.of("name")).toString();
                    while (name.startsWith(QLatin1Char('*'))) name.removeFirst();
                    bottom.insert(name, oldStyles ? alignment < 4 : alignment <= 3);
                }
            }
            continue;
        }
        if (row.startsWith(u"Format:")) {
            events = columnsOf(row.sliced(7));
            eventFormat = line;
        }
        if (!row.startsWith(u"Dialogue:")) continue;
        const QList<QStringView> fields = events.split(row.sliced(9));
        const QStringView words = fields.value(events.of("text"));
        QString style = fields.value(events.of("style")).toString();
        while (style.startsWith(QLatin1Char('*'))) style.removeFirst();
        bool low = bottom.value(style, true);
        for (const auto &tag : aligned.globalMatchView(words))
            low = tag.capturedView(1).isEmpty() ? tag.capturedView(2).toInt() < 4 : tag.capturedView(1).toInt() <= 3;
        if (!low || !fields.value(events.of("effect")).isEmpty() || placed.matchView(words).hasMatch()) {
            placedLines << line;
            continue;
        }
        Cue cue;
        static const QRegularExpression clock(QStringLiteral(R"(^(\d+):(\d+):(\d+)[.:](\d+)$)"));
        const auto from = clock.matchView(fields.value(events.of("start"))), to = clock.matchView(fields.value(events.of("end")));
        if (!from.hasMatch() || !to.hasMatch()) continue;
        cue.start = seconds(from.capturedView(1), from.capturedView(2), from.capturedView(3), from.capturedView(4));
        cue.end = seconds(to.capturedView(1), to.capturedView(2), to.capturedView(3), to.capturedView(4));
        takeText(words, true, cue);
        cues << cue;
    }
    while (!head.isEmpty() && head.last().trimmed().isEmpty()) head.removeLast();
    if (!placedLines.isEmpty())
        signsOut = (head + QStringList{QString(), QStringLiteral("[Events]"), eventFormat} + placedLines).join(QLatin1Char('\n')).toUtf8();
    return cues;
}

void joinTo(Cue &cue, const Cue &below) {
    const int at = int(cue.text.size()) + 1;
    cue.text += QLatin1Char('\n') + below.text;
    for (const auto &[from, length] : below.italics) cue.italics.append({from + at, length});
}

QList<Cue> tidied(QList<Cue> cues) {
    cues.removeIf([](const Cue &cue) { return cue.text.isEmpty(); });
    std::stable_sort(cues.begin(), cues.end(), [](const Cue &a, const Cue &b) { return a.start < b.start; });
    QList<Cue> out;
    for (qsizetype i = 0; i < cues.size(); ++i) {
        Cue &cue = cues[i];
        if (cue.end <= cue.start) cue.end = i + 1 < cues.size() ? qMin(cues[i + 1].start, cue.start + 4) : cue.start + 4;
        if (!out.isEmpty()) {
            Cue &last = out.last();
            const bool sameStart = std::abs(cue.start - last.start) < 0.05, sameEnd = std::abs(cue.end - last.end) < 0.05;
            if (cue.text == last.text && cue.start <= last.end + 0.05) { last.end = qMax(last.end, cue.end); continue; }
            if (sameStart && sameEnd && cue.top == last.top) { joinTo(last, cue); continue; }
            // overlaps of a few hundredths would flash one cue above the other
            if (cue.start < last.end && last.end - cue.start < 0.1) last.end = cue.start;
        }
        if (cue.end > cue.start) out << cue;
    }
    return out;
}

enum Script { None, Latin, Han, Kana, Hangul, Cyrillic, Arabic, Thai, Hebrew, Greek, Devanagari, ScriptCount };

Script scriptOf(char32_t c) {
    switch (QChar::script(c)) {
    case QChar::Script_Latin:      return Latin;
    case QChar::Script_Han:        return Han;
    case QChar::Script_Hiragana:
    case QChar::Script_Katakana:   return Kana;
    case QChar::Script_Hangul:     return Hangul;
    case QChar::Script_Cyrillic:   return Cyrillic;
    case QChar::Script_Arabic:     return Arabic;
    case QChar::Script_Thai:       return Thai;
    case QChar::Script_Hebrew:     return Hebrew;
    case QChar::Script_Greek:      return Greek;
    case QChar::Script_Devanagari: return Devanagari;
    default:                       return None;
    }
}

std::array<int, ScriptCount> letters(QStringView text) {
    std::array<int, ScriptCount> count{};
    for (const char32_t c : text.toUcs4()) ++count[scriptOf(c)];
    return count;
}

// a Chinese or Japanese line may hold a Latin name, a Latin one no character of theirs
Script lineScript(QStringView line) {
    const auto count = letters(line);
    if (count[Kana] > 0) return Kana;
    if (count[Han] > 0) return Han;
    if (count[Hangul] > 0) return Hangul;
    int best = None;
    for (int script = Latin; script < ScriptCount; ++script)
        if (count[script] > 0 && (best == None || count[script] > count[best])) best = script;
    return Script(best);
}

Cue lines(const Cue &cue, const QStringList &all, qsizetype from, qsizetype count) {
    Cue part = cue;
    part.italics.clear();
    part.text = all.mid(from, count).join(QLatin1Char('\n'));
    const int at = int(all.mid(0, from).join(QLatin1Char('\n')).size()) + (from > 0 ? 1 : 0);
    for (const auto &[start, length] : cue.italics) {
        const int first = qMax(start, at), last = qMin(start + length, at + int(part.text.size()));
        if (last > first) part.italics.append({first - at, last - first});
    }
    return part;
}

// where the second language begins in a block, 0 when it holds one alone
qsizetype turn(const QStringList &all, Script above, Script below) {
    QList<Script> scripts;
    for (const QString &line : all) scripts << lineScript(line);
    for (qsizetype i = 1; i < all.size(); ++i) {
        const auto holds = [&](qsizetype from, qsizetype to, Script script) {
            bool any = false;
            for (qsizetype j = from; j < to; ++j) {
                if (scripts[j] != script && scripts[j] != None) return false;
                any |= scripts[j] == script;
            }
            return any;
        };
        if (holds(0, i, above) && holds(i, all.size(), below)) return i;
    }
    // a Japanese line without kana looks Chinese
    const bool related = (above == Kana && below == Han) || (above == Han && below == Kana);
    const bool alike = std::all_of(scripts.cbegin(), scripts.cend(), [](Script script) { return script == Han; });
    return related && alike && all.size() % 2 == 0 ? all.size() / 2 : 0;
}

void split(CueSheet &sheet) {
    QHash<std::pair<int, int>, int> pairs;
    for (const Cue &cue : std::as_const(sheet.cues)) {
        const QStringList all = cue.text.split(QLatin1Char('\n'));
        if (all.size() < 2) continue;
        const Script first = lineScript(all.first()), last = lineScript(all.last());
        if (first != None && last != None && first != last && turn(all, first, last) > 0) ++pairs[{first, last}];
    }
    std::pair<int, int> best;
    int most = 0;
    for (auto it = pairs.cbegin(); it != pairs.cend(); ++it)
        if (it.value() > most) { most = it.value(); best = it.key(); }
    // a name spelled out below a line now and then is no second language
    if (most < 3 || most * 5 < sheet.cues.size() * 2) return;

    const Script above = Script(best.first), below = Script(best.second);
    QList<Cue> top, bottom;
    for (const Cue &cue : std::as_const(sheet.cues)) {
        const QStringList all = cue.text.split(QLatin1Char('\n'));
        if (const qsizetype at = turn(all, above, below); at > 0) {
            top << lines(cue, all, 0, at);
            bottom << lines(cue, all, at, all.size() - at);
            continue;
        }
        if (const qsizetype at = turn(all, below, above); at > 0) {
            bottom << lines(cue, all, 0, at);
            top << lines(cue, all, at, all.size() - at);
            continue;
        }
        (lineScript(cue.text) == below ? bottom : top) << cue;
    }
    sheet.cues = top;
    sheet.other = bottom;
}

}

QString Cues::decode(const QByteArray &bytes, const QString &lang) {
    if (const auto marked = QStringConverter::encodingForData(bytes)) return QString(QStringDecoder(*marked)(bytes));
    // UTF-16 without a BOM has a zero in every other byte of its digits and arrows
    if (const qsizetype zeros = bytes.first(qMin<qsizetype>(bytes.size(), 4000)).count('\0'); zeros * 8 > qMin<qsizetype>(bytes.size(), 4000)) {
        const bool bigEndian = bytes.indexOf('\0') % 2 == 0;
        return QString(QStringDecoder(bigEndian ? QStringConverter::Utf16BE : QStringConverter::Utf16LE)(bytes));
    }
    const QString utf8 = QString::fromUtf8(bytes);
    const qsizetype broken = utf8.count(QChar::ReplacementCharacter);
    const qsizetype special = std::count_if(utf8.cbegin(), utf8.cend(), [](QChar c) { return c.unicode() >= 0x80; });
    if (broken * 20 <= special) return utf8;

    QString best;
    double most = 0.12;
    const bool traditional = lang == QLatin1String("zh-Hant");
    for (const char *charset : {"GB18030", "Big5", "Shift_JIS", "windows-949", "EUC-JP"}) {
        const QString text = decoded(bytes, charset);
        const double found = sense(text) + (traditional && !qstrcmp(charset, "Big5") ? 0.05 : 0);
        if (found > most) {
            most = found;
            best = text;
        }
    }
    if (!best.isEmpty()) return best;
    const QString text = decoded(bytes, singleByteCharset(bytes, lang));
    return text.isEmpty() ? QString::fromLatin1(bytes) : text;
}

namespace {
QString languageOf(const QList<Cue> &cues) {
    const QString script = Cues::scriptLanguage(cues);
    if (!script.isEmpty() && script != QLatin1String("ru") && script != QLatin1String("ar")) return script;
    QString text;
    // from past the first quarter, since a song can begin it
    for (qsizetype i = cues.size() / 4; i < cues.size() && text.size() < 4000; ++i) text += cues[i].text + QLatin1Char('\n');
    if (text.size() < 1000) return script;
    const QString told = TrackLanguage::of(Platform::languageOf(text));
    // Windows takes Tagalog and Japanese in Latin letters for a language of Africa
    static const QStringList never{"ha", "ig", "nso", "rw", "tn", "yo"};
    return told.isEmpty() || never.contains(told) ? script : told;
}
}

CueSheet Cues::parse(const QString &text) {
    QString plain = text;
    plain.replace(QLatin1String("\r\n"), QLatin1String("\n")).replace(QLatin1Char('\r'), QLatin1Char('\n'));
    const QStringList rows = plain.split(QLatin1Char('\n'));
    CueSheet sheet;
    if (plain.contains(QLatin1String("[Events]"), Qt::CaseInsensitive)) {
        sheet.cues = tidied(parseStyled(rows, sheet.signs));
        // ffmpeg writes this for plain text it converted
        sheet.styled = !plain.contains(QLatin1String("Script generated by FFmpeg"));
    } else if (plain.contains(QLatin1String("->"))) {
        sheet.cues = tidied(parseTimed(rows, plain.trimmed().startsWith(QLatin1String("WEBVTT"))));
    }
    split(sheet);
    sheet.lang = languageOf(sheet.cues);
    sheet.otherLang = languageOf(sheet.other);
    return sheet;
}

QString Cues::scriptLanguage(const QList<Cue> &cues) {
    std::array<int, ScriptCount> count{};
    QString text;
    for (const Cue &cue : cues) {
        const auto part = letters(cue.text);
        for (int i = 0; i < ScriptCount; ++i) count[i] += part[i];
        if (text.size() < 4000) text += cue.text;
    }
    count[None] = 0;
    if (count[Kana] * 5 > count[Han] && count[Kana] > count[Latin]) return QStringLiteral("ja");
    const int most = int(std::max_element(count.cbegin(), count.cend()) - count.cbegin());
    switch (count[most] > 0 ? most : None) {
    case Han: {
        const QString simplified = Platform::simplifiedChinese(text);
        int changed = 0;
        for (qsizetype i = 0; i < qMin(text.size(), simplified.size()); ++i) changed += text[i] != simplified[i];
        return changed * 10 > letters(text)[Han] ? QStringLiteral("zh-Hant") : QStringLiteral("zh-Hans");
    }
    case Kana:       return QStringLiteral("ja");
    case Hangul:     return QStringLiteral("ko");
    case Cyrillic:   return QStringLiteral("ru");
    case Arabic:     return QStringLiteral("ar");
    case Thai:       return QStringLiteral("th");
    case Hebrew:     return QStringLiteral("he");
    case Greek:      return QStringLiteral("el");
    case Devanagari: return QStringLiteral("hi");
    default:         return {};
    }
}

CueFit Cues::fit(const QList<Cue> &cues, const QList<Cue> &reference) {
    constexpr double kReach = 90, kBin = 0.1, kNear = 0.35;
    constexpr int kBins = int(2 * kReach / kBin) + 1;
    // films play at 23.976, 24 or 25 pictures a second, and a file is timed for one of them
    constexpr double kRates[] = {1, 25 / 23.976, 23.976 / 25, 25 / 24.0, 24 / 25.0, 24 / 23.976, 23.976 / 24};
    const double fewer = double(qMin(cues.size(), reference.size())), more = double(qMax(cues.size(), reference.size()));
    CueFit best;
    if (fewer < 12) return best;
    const auto startsOf = [](const QList<Cue> &list, double rate) {
        QList<double> starts;
        for (const Cue &cue : list) starts << cue.start * rate;
        std::sort(starts.begin(), starts.end());
        return starts;
    };
    const QList<double> fixed = startsOf(reference, 1);

    for (const double rate : kRates) {
        const QList<double> free = startsOf(cues, rate);
        QList<int> bins(kBins, 0);
        for (const double at : free)
            for (auto it = std::lower_bound(fixed.cbegin(), fixed.cend(), at - kReach); it != fixed.cend() && *it <= at + kReach; ++it)
                ++bins[int(std::lround((*it - at + kReach) / kBin))];
        int peak = 0, most = -1;
        for (int i = 2; i + 2 < kBins; ++i)
            if (const int sum = bins[i - 2] + 2 * bins[i - 1] + 3 * bins[i] + 2 * bins[i + 1] + bins[i + 2]; sum > most) { most = sum; peak = i; }
        const double about = peak * kBin - kReach;
        // go by the shorter list, as a dense one has a line near any moment
        const bool byFree = free.size() <= fixed.size();
        const QList<double> &few = byFree ? free : fixed, &many = byFree ? fixed : free;
        QList<double> apart;
        for (const double start : few) {
            const double at = byFree ? start + about : start - about;
            const auto after = std::lower_bound(many.cbegin(), many.cend(), at);
            double nearest = kNear + 1;
            if (after != many.cend()) nearest = *after - at;
            if (after != many.cbegin() && at - *(after - 1) < std::abs(nearest)) nearest = *(after - 1) - at;
            if (std::abs(nearest) <= kNear) apart << (byFree ? nearest : -nearest);
        }
        const double share = double(apart.size()) / fewer;
        // another speed has to be clearly better, since some of them hardly differ over an episode
        if (apart.isEmpty() || share <= best.share + (rate == 1 ? 0 : 0.08)) continue;
        std::nth_element(apart.begin(), apart.begin() + apart.size() / 2, apart.end());
        best = {about + apart[apart.size() / 2], rate, share, false};
    }
    const double chance = qMin(0.9, 2 * kNear * more / qMax(1.0, fixed.last() - fixed.first()));
    best.good = best.share >= chance + 4.5 * std::sqrt(chance * (1 - chance) / fewer) + 0.08;
    return best;
}

QList<Cue> Cues::moved(QList<Cue> cues, const CueFit &by) {
    for (Cue &cue : cues) {
        cue.start = cue.start * by.rate + by.shift;
        cue.end = cue.end * by.rate + by.shift;
    }
    return cues;
}

QString Cues::retimed(const QString &text, const CueFit &by) {
    const auto written = [](double at, int hours, int digits, char point) {
        const qint64 unit = qint64(std::pow(10, digits)), parts = std::llround(qMax(0.0, at) * double(unit)), whole = parts / unit;
        const QChar zero(QLatin1Char('0'));
        return QStringLiteral("%1:%2:%3%4%5").arg(whole / 3600, hours, 10, zero).arg(whole / 60 % 60, 2, 10, zero)
                   .arg(whole % 60, 2, 10, zero).arg(QLatin1Char(point)).arg(parts % unit, digits, 10, zero);
    };
    const QString plain = QString(text).remove(QLatin1Char('\r'));
    const char point = plain.trimmed().startsWith(QLatin1String("WEBVTT")) ? '.' : ',';
    QStringList kept;
    bool gone = false;
    for (QString row : plain.split(QLatin1Char('\n'))) {
        if (row.startsWith(QLatin1String("Dialogue:")) || row.startsWith(QLatin1String("Comment:"))) {
            static const QRegularExpression stamp(QStringLiteral(R"((\d+):(\d{1,2}):(\d{1,2})[.,](\d{1,3}))"));
            double end = 1;
            qsizetype from = 0;
            // only the first two times, as the words after them can hold another
            for (int i = 0; i < 2; ++i)
                if (const auto match = stamp.match(row, from); match.hasMatch()) {
                    end = seconds(match.capturedView(1), match.capturedView(2), match.capturedView(3), match.capturedView(4)) * by.rate + by.shift;
                    const QString moved = written(end, 1, 2, '.');
                    from = match.capturedStart() + moved.size();
                    row.replace(match.capturedStart(), match.capturedLength(), moved);
                }
            if (end > 0) kept << row;
        } else if (const auto match = timing().match(row); match.hasMatch()) {
            const auto at = [&](int i) {
                return seconds(match.capturedView(i), match.capturedView(i + 1), match.capturedView(i + 2), match.capturedView(i + 3)) * by.rate + by.shift;
            };
            gone = at(5) <= 0;
            if (!gone) kept << written(at(1), 2, 3, point) + QStringLiteral(" --> ") + written(at(5), 2, 3, point) + match.captured(9);
        } else {
            gone = gone && !row.trimmed().isEmpty();
            if (!gone) kept << row;
        }
    }
    return kept.join(QLatin1Char('\n'));
}

QList<Cue> Cues::together(QList<Cue> second, const QList<Cue> &first) {
    constexpr double kSame = 0.4;
    QList<double> starts, ends;
    for (const Cue &cue : first) {
        starts << cue.start;
        ends << cue.end;
    }
    std::sort(ends.begin(), ends.end());
    const auto nearest = [](const QList<double> &marks, double at) {
        const auto after = std::lower_bound(marks.cbegin(), marks.cend(), at);
        double found = at, apart = kSame;
        for (auto it = after == marks.cbegin() ? after : after - 1; it != marks.cend() && it <= after; ++it)
            if (std::abs(*it - at) < apart) { apart = std::abs(*it - at); found = *it; }
        return found;
    };
    for (qsizetype i = 0; i < second.size(); ++i) {
        const Cue was = second[i];
        double start = nearest(starts, was.start), end = nearest(ends, was.end);
        // clamped so two short lines of second keep their order
        if (i > 0 && was.start >= second[i - 1].end) start = qMax(start, second[i - 1].end);
        if (i + 1 < second.size() && was.end <= second[i + 1].start) end = qMin(end, nearest(starts, second[i + 1].start));
        if (end - start < 0.3) continue;
        second[i].start = start;
        second[i].end = end;
    }
    return second;
}

QList<Cue> Cues::at(const QList<Cue> &cues, double time) {
    QList<Cue> shown;
    for (const Cue &cue : cues) {
        if (cue.start > time) break;
        if (time < cue.end) shown << cue;
    }
    return shown;
}
