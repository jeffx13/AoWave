#include "media/player/tracks.h"
#include "providers/provider.h"
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QLocale>
#include <QRegularExpression>
#include <limits>

namespace {
QJsonObject toJson(const TrackPrefs::Pick &pick) {
    QJsonObject json;
    if (!pick.title.isEmpty()) json["title"] = pick.title;
    if (!pick.lang.isEmpty()) json["lang"] = pick.lang;
    if (pick.index >= 0) json["index"] = pick.index;
    if (pick.found) json["found"] = true;
    if (pick.off) json["off"] = true;
    return json;
}

TrackPrefs::Pick pickOf(const QJsonObject &json) {
    return {json["title"].toString(), json["lang"].toString(), json["index"].toInt(-1), json["found"].toBool(), json["off"].toBool()};
}
}

TrackPrefs TrackPrefs::parse(const QString &stored) {
    const QJsonObject json = QJsonDocument::fromJson(stored.toUtf8()).object();
    TrackPrefs prefs;
    prefs.first            = pickOf(json["first"].toObject());
    prefs.second           = pickOf(json["second"].toObject());
    prefs.subtitlesVisible = !json["hidden"].toBool();
    prefs.audioTitle       = json["audio"].toString();
    prefs.audioIndex       = json["audioIndex"].toInt(-1);
    prefs.audioDelay       = json["audioDelay"].toDouble();
    prefs.danmaku          = json["danmaku"].toInt(-1);
    const QJsonObject releases = json["releases"].toObject(), delays = json["delays"].toObject();
    for (auto it = releases.begin(); it != releases.end(); ++it) prefs.releases.insert(it.key(), it->toString());
    for (auto it = delays.begin(); it != delays.end(); ++it) prefs.delays.insert(it.key(), it->toDouble());
    if (const QJsonObject frame = json["frame"].toObject(); !frame.isEmpty())
        prefs.frame = {frame["fit"].toString(), frame["aspect"].toString(), qBound(100, frame["zoom"].toInt(), 200),
                       qBound(0, frame["rotate"].toInt(), 270), frame["deinterlace"].toBool(),
                       frame["greyBlacks"].toBool(), frame["bars"].toBool()};
    for (const QJsonValue &one : json["danmakuFrom"].toArray())
        prefs.comments << Comments{one["from"].toString(), one["show"].toString(), one["offset"].toInt()};
    prefs.ownOff = json["ownDanmakuOff"].toBool();
    for (const QJsonValue &one : json["danmakuRefused"].toArray()) prefs.refused << one.toString();
    return prefs;
}

QString TrackPrefs::toString() const {
    QJsonObject json, taken, moved;
    const auto keep = [&json](const char *name, const QJsonObject &part) { if (!part.isEmpty()) json[QLatin1String(name)] = part; };
    keep("first", toJson(first));
    keep("second", toJson(second));
    if (!subtitlesVisible) json["hidden"] = true;
    if (!audioTitle.isEmpty()) json["audio"] = audioTitle;
    if (audioIndex >= 0) json["audioIndex"] = audioIndex;
    if (audioDelay != 0) json["audioDelay"] = audioDelay;
    if (danmaku >= 0) json["danmaku"] = danmaku;
    for (auto it = releases.cbegin(); it != releases.cend(); ++it) taken[it.key()] = it.value();
    for (auto it = delays.cbegin(); it != delays.cend(); ++it) moved[it.key()] = it.value();
    keep("releases", taken);
    keep("delays", moved);
    if (frame != Frame{})
        json["frame"] = QJsonObject{{"fit", frame.fit}, {"aspect", frame.aspect}, {"zoom", frame.zoom}, {"rotate", frame.rotate},
                                    {"deinterlace", frame.deinterlace}, {"greyBlacks", frame.greyBlacks}, {"bars", frame.bars}};
    QJsonArray on;
    for (const Comments &one : comments) on << QJsonObject{{"from", one.from}, {"show", one.show}, {"offset", one.offset}};
    if (!on.isEmpty()) json["danmakuFrom"] = on;
    if (ownOff) json["ownDanmakuOff"] = true;
    if (!refused.isEmpty()) json["danmakuRefused"] = QJsonArray::fromStringList(refused);
    return json.isEmpty() ? QString() : QString::fromUtf8(QJsonDocument(json).toJson(QJsonDocument::Compact));
}

int TrackPrefs::pickVideo(const QList<int> &heights, int savedHeight, int savedWithin) {
    if (heights.isEmpty() || savedHeight < 0) return -1;
    int start = -1, count = 0;
    for (int i = 0; i < heights.size(); ++i)
        if (heights[i] == savedHeight) { if (start < 0) start = i; ++count; }
    if (start >= 0) return start + qMin(savedWithin, count - 1);

    int best = 0, bestDiff = std::numeric_limits<int>::max();
    for (int i = 0; i < heights.size(); ++i) {
        const int diff = qAbs(heights[i] - savedHeight);
        if (diff < bestDiff) { bestDiff = diff; best = i; }
    }
    return best;
}

namespace {
struct Language { const char *code, *codes, *name; };
constexpr Language kLanguages[] = {
    {"en", "en,eng", "English"},
    {"ja", "ja,jpn", "Japanese"},
    {"zh-Hans", "zh-Hans,zh-CN,zh-SG,chs,zh,chi,zho", "Chinese"},
    {"zh-Hant", "zh-Hant,zh-TW,zh-HK,cht,zh,chi,zho", "Chinese"},
    {"ko", "ko,kor", "Korean"},
    {"es", "es,spa", "Spanish"},
    {"pt", "pt,por", "Portuguese"},
    {"fr", "fr,fre,fra", "French"},
    {"de", "de,ger,deu", "German"},
    {"it", "it,ita", "Italian"},
    {"ru", "ru,rus", "Russian"},
    {"ar", "ar,ara", "Arabic"},
    {"id", "id,ind", "Indonesian"},
    {"th", "th,tha", "Thai"},
    {"vi", "vi,vie", "Vietnamese"},
};
}

QString TrackLanguage::codes(const QString &language) {
    for (const Language &entry : kLanguages)
        if (language == QLatin1String(entry.code)) return QLatin1String(entry.codes);
    return {};
}

namespace {
int chineseScript(const QString &code, const QString &title = QString()) {
    static const QStringList simplified{"zh-hans", "zh-cn", "zh-sg", "chs"}, traditional{"zh-hant", "zh-tw", "zh-hk", "zh-mo", "cht"};
    const QString lower = code.trimmed().toLower();
    const auto in = [&lower](const QStringList &list) {
        return std::any_of(list.cbegin(), list.cend(), [&lower](const QString &c) {
            return lower == c || lower.startsWith(c + QLatin1Char('-'));
        });
    };
    if (in(simplified)) return 1;
    if (in(traditional)) return 2;
    // fansubs shorten both; two letters alone can mean anything unless the language is known
    static const QRegularExpression simple(QString::fromUtf8(R"(简|simplified|(?<![a-z])chs(?![a-z]))"), QRegularExpression::CaseInsensitiveOption),
        full(QString::fromUtf8(R"(繁|traditional|(?<![a-z])(?:cht|big5)(?![a-z]))"), QRegularExpression::CaseInsensitiveOption),
        sc(QStringLiteral(R"((?<![a-z])(?:sc|gb)(?![a-z]))"), QRegularExpression::CaseInsensitiveOption),
        tc(QStringLiteral(R"((?<![a-z])tc(?![a-z]))"), QRegularExpression::CaseInsensitiveOption);
    const bool chinese = lower.startsWith(QLatin1String("zh")) || lower == QLatin1String("chi");
    if (title.contains(simple) || (chinese && title.contains(sc))) return 1;
    if (title.contains(full) || (chinese && title.contains(tc))) return 2;
    return 0;
}
}

QString TrackLanguage::displayName(const QString &code) {
    QString tag = code.trimmed().toLower();
    tag.replace(QLatin1Char('_'), QLatin1Char('-'));
    // two Chinese tracks differ only in their script
    if (const int script = chineseScript(tag))
        return script == 1 ? QStringLiteral("简体中文") : QStringLiteral("繁體中文");
    const QLocale locale(tag.section(QLatin1Char('-'), 0, 0));
    if (locale.language() == QLocale::C || locale.language() == QLocale::AnyLanguage) return code;
    return Provider::languageName(locale.name().section(QLatin1Char('_'), 0, 0));
}

namespace {
// every language's English and own name
const QHash<QString, QString> &languageNames() {
    static const QHash<QString, QString> names = [] {
        QHash<QString, QString> found;
        // a language Qt has no locale for answers with the name of another
        const auto own = [](QLocale::Language language) {
            const QLocale locale(language);
            return locale.language() == language ? locale.nativeLanguageName() : QString();
        };
        for (const bool english : {true, false})
            for (int i = QLocale::C + 1; i <= QLocale::LastLanguage; ++i) {
                const auto language = QLocale::Language(i);
                const QString code = QLocale::languageToCode(language, QLocale::ISO639Part1);
                const QString name = (english ? QLocale::languageToString(language) : own(language)).toLower();
                if (!code.isEmpty() && name.size() > 1 && !found.contains(name)) found.insert(name, code);
            }
        return found;
    }();
    return names;
}
}

QString TrackLanguage::of(const QString &lang, const QString &title) {
    QString tag = lang.trimmed().toLower();
    tag.replace(QLatin1Char('_'), QLatin1Char('-'));
    const QString base = tag.section(QLatin1Char('-'), 0, 0);
    QString code;
    if (!base.isEmpty() && base != QLatin1String("und") && base != QLatin1String("mis") && base != QLatin1String("mul")) {
        for (const Language &entry : kLanguages)
            if (code.isEmpty() && QString::fromLatin1(entry.codes).toLower().split(QLatin1Char(',')).contains(base))
                code = QString::fromLatin1(entry.code).section(QLatin1Char('-'), 0, 0);
        if (code.isEmpty()) code = QLocale::languageToCode(QLocale::codeToLanguage(base), QLocale::ISO639Part1);
        if (code.isEmpty()) code = languageNames().value(base, base);
    } else {
        static const QRegularExpression word(QStringLiteral(R"([\p{L}\p{M}]+)"));
        QStringList found;
        for (const auto &match : word.globalMatch(title.toLower()))
            if (const QString named = languageNames().value(match.captured()); !named.isEmpty()) found << named;
        // "Latin American Spanish" names two languages
        for (const Language &entry : kLanguages)
            if (const QString known = QString::fromLatin1(entry.code).section(QLatin1Char('-'), 0, 0); code.isEmpty() && found.contains(known))
                code = known;
        if (code.isEmpty()) code = found.value(0);
        // 简体中文, 日语, 英文字幕
        static constexpr std::pair<char16_t, const char *> signs[] = {
            {u'中', "zh"}, {u'简', "zh"}, {u'繁', "zh"}, {u'日', "ja"}, {u'英', "en"}, {u'韩', "ko"}, {u'韓', "ko"}};
        for (const auto &[sign, language] : signs)
            if (code.isEmpty() && title.contains(QChar(sign))) code = QLatin1String(language);
    }
    if (code != QLatin1String("zh") && !code.isEmpty()) return code;
    const int script = chineseScript(tag, title);
    return script == 1 ? QStringLiteral("zh-Hans") : script == 2 ? QStringLiteral("zh-Hant") : code;
}

QString TrackLanguage::ofFile(const QString &name) {
    static const QRegularExpression last(QStringLiteral(R"([.\s_\[(-]([a-z]{2,10}(?:[-_](?:hans|hant|cn|tw|hk|br|us|gb))?)[\])]?$)"),
                                         QRegularExpression::CaseInsensitiveOption);
    const QString word = last.match(name).captured(1).toLower();
    const QString base = word.section(QRegularExpression(QStringLiteral("[-_]")), 0, 0);
    const bool chinese = base == QLatin1String("chs") || base == QLatin1String("cht");
    // three letters are as often a release group's as a language's
    const bool known = chinese || languageNames().contains(base) || (base.size() == 2 && QLocale::codeToLanguage(base) != QLocale::AnyLanguage)
                       || std::any_of(std::begin(kLanguages), std::end(kLanguages), [&](const Language &entry) {
                              return QString::fromLatin1(entry.codes).toLower().split(QLatin1Char(',')).contains(base);
                          });
    return known ? of(word) : QString();
}

bool TrackLanguage::same(const QString &one, const QString &other) {
    if (one.isEmpty() || other.isEmpty()) return false;
    if (one == other) return true;
    const QString chinese = QStringLiteral("zh");
    return (one == chinese && other.startsWith(QLatin1String("zh-"))) || (other == chinese && one.startsWith(QLatin1String("zh-")));
}

QString TrackLanguage::truer(const QString &said, const QString &told) {
    if (told.isEmpty()) return said;
    // neither words nor letters are sure to tell these apart
    static const QStringList kin[] = {{"id", "ms"}, {"nb", "nn", "no", "da"}, {"hr", "sr", "bs", "sl"}, {"cs", "sk"},
                                      {"ru", "uk", "be", "bg", "mk", "sr", "kk"}, {"ar", "fa", "ur", "ps"}};
    for (const QStringList &group : kin)
        if (group.contains(said) && group.contains(told)) return said;
    return told;
}

QString TrackLanguage::fontFamily(const QString &code) {
    static const QHash<QString, QString> families{{"ja", "Yu Gothic UI"}, {"zh", "Microsoft YaHei UI"}, {"zh-Hans", "Microsoft YaHei UI"},
                                                  {"zh-Hant", "Microsoft JhengHei UI"}, {"ko", "Malgun Gothic"}};
    return families.value(code);
}

QString TrackLanguage::label(const QString &title, const QString &lang) {
    const QString shown = displayName(lang);
    if (title.isEmpty() || lang.isEmpty()) return title.isEmpty() ? shown : title;
    const QString said = title.toLower();
    const QLocale::Language language = QLocale::codeToLanguage(lang.section(QLatin1Char('-'), 0, 0));
    if (!title.contains(QLatin1Char(' ')) && QLocale::codeToLanguage(said.section(QLatin1Char('-'), 0, 0)) == language) return shown;
    for (const QString &name : {shown, QLocale::languageToString(language), QLocale(language).nativeLanguageName()}) {
        if (said == name.toLower()) return shown;
        if (!name.isEmpty() && said.contains(name.toLower())) return title;
    }
    return title + QStringLiteral(" · ") + shown;
}

int TrackPrefs::pickAudio(const QStringList &titles, const QString &savedTitle, int savedRank) {
    if (!savedTitle.isEmpty())
        if (const int exact = int(titles.indexOf(savedTitle)); exact >= 0) return exact;
    if (savedRank >= 0 && savedRank < titles.size()) return savedRank;
    return -1;
}
