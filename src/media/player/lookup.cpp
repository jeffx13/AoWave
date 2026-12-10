#include "media/player/lookup.h"
#include "app/settings.h"
#include "media/player/tracks.h"
#include "net/client.h"
#include "system/mediasession.h"
#include "system/platform.h"
#include <QHash>
#include <QMutex>
#include <QRegularExpression>
#include <QTextBoundaryFinder>
#include <QUrl>
#include <QtConcurrent/QtConcurrentRun>
#include <algorithm>
#include <utility>

namespace {

struct Named { Dictionary::Source source; const char *key, *label; };
constexpr Named kNamed[] = {{Dictionary::Jisho, "jisho", "Jisho"}, {Dictionary::Youdao, "youdao", "Youdao"},
                            {Dictionary::Wiktionary, "wiktionary", "Wiktionary"}};
QString keyOf(Dictionary::Source source) {
    return QLatin1String(std::ranges::find(kNamed, source, &Named::source)->key);
}

QString baseOf(const QString &lang) { return lang.section(QLatin1Char('-'), 0, 0).toLower(); }

bool isHiragana(QChar c) { return c >= QChar(0x3041) && c <= QChar(0x309F); }

const QStringList &particles() {
    static const QStringList all{QStringLiteral("は"), QStringLiteral("が"), QStringLiteral("を"), QStringLiteral("に"), QStringLiteral("へ"),
                                 QStringLiteral("と"), QStringLiteral("で"), QStringLiteral("も"), QStringLiteral("の"), QStringLiteral("や"),
                                 QStringLiteral("から"), QStringLiteral("まで"), QStringLiteral("より")};
    return all;
}

// what closes a sentence after its last word
const QStringList &closings() {
    static const QStringList all{QStringLiteral("よ"), QStringLiteral("ね"), QStringLiteral("な"), QStringLiteral("か"), QStringLiteral("わ"),
                                 QStringLiteral("ぞ"), QStringLiteral("ぜ"), QStringLiteral("よね"), QStringLiteral("です"), QStringLiteral("けど")};
    return all;
}

QString withoutTags(QString html) {
    static const QRegularExpression style(QStringLiteral("<style.*?</style>"), QRegularExpression::DotMatchesEverythingOption),
        tag(QStringLiteral("<[^>]*>"));
    return Html::plain(html.remove(style).remove(tag));
}

// good answers are kept while the app runs, an empty one for a word the site does not have
std::optional<QJsonObject> answerOf(Client &client, const QString &url, const QMap<QString, QString> &params = {},
                                    const QMap<QString, QString> &headers = {}, bool (*good)(const QJsonObject &) = nullptr) {
    static QMutex mutex;
    static QHash<QString, QJsonObject> answers;
    const QString key = Client::urlWithParams(url, params);
    {
        const QMutexLocker lock(&mutex);
        if (const auto known = answers.constFind(key); known != answers.cend()) return *known;
    }
    const auto response = client.get(url, headers, params);
    if (response.code != 200 && response.code != 404) return std::nullopt;
    const QJsonObject answer = response.code == 200 ? response.toJsonObject() : QJsonObject();
    // a page in place of JSON says nothing about the word
    if (response.code == 200 && answer.isEmpty()) return std::nullopt;
    if (good && !good(answer)) return answer;
    const QMutexLocker lock(&mutex);
    if (answers.size() > 300) answers.clear();
    answers.insert(key, answer);
    return answer;
}

std::optional<QJsonObject> jisho(Client &client, const QString &keyword) {
    return answerOf(client, QStringLiteral("https://jisho.org/api/v1/search/words"), {{"keyword", keyword}});
}

std::optional<QJsonObject> youdao(Client &client, const QString &word, const QString &lang) {
    return answerOf(client, QStringLiteral("https://dict.youdao.com/jsonapi"),
                    {{"q", word}, {"le", lang == QLatin1String("ja") ? "ja" : "en"},
                     {"dicts", R"({"count":99,"dicts":[["ec","ce","newjc","blng_sents_part","web_trans"]]})"}});
}

std::optional<QJsonObject> wiktionary(Client &client, const QString &word) {
    // Wiktionary refuses browsers' User-Agents here but answers a program's
    return answerOf(client, QStringLiteral("https://en.wiktionary.org/api/rest_v1/page/definition/")
                                + QString::fromLatin1(QUrl::toPercentEncoding(QString(word).replace(QLatin1Char(' '), QLatin1Char('_')))),
                    {}, {{"User-Agent", "VideoPlayer/1.0"}});
}

// how much of a phrase a spelling stands for, and whether letter by letter or but for its ending
struct Covered {
    int  length = 0;
    bool whole = false;
    bool operator<(const Covered &other) const { return std::pair(whole, length) < std::pair(other.whole, other.length); }
};
Covered covered(const QString &spelling, const QString &phrase, int span, bool first) {
    int shared = 0;
    while (shared < spelling.size() && shared < phrase.size() && spelling[shared] == phrase[shared]) ++shared;
    if (spelling.isEmpty() || shared == spelling.size()) return {shared, shared > 0};
    const QStringView rest = QStringView(spelling).mid(shared);
    // 食べる is 食べました but for its end, する and 来る change whole
    const bool ending = rest.size() <= 3 && std::all_of(rest.begin(), rest.end(), isHiragana);
    return {ending && span > shared && (shared > 0 || (first && spelling.size() <= 2)) ? span : 0, false};
}

QStringList strings(const QJsonValue &list) {
    QStringList all;
    for (const QJsonValue &one : list.toArray())
        if (const QString text = one.toString().trimmed(); !text.isEmpty()) all << text;
    return all;
}

// Youdao gives a text bare, as a list of texts and links, or under one of two keys
QString textIn(const QJsonValue &value) {
    if (value.isArray()) {
        QString all;
        for (const QJsonValue &part : value.toArray()) all += textIn(part);
        return all;
    }
    if (value.isObject()) return textIn(value[u"#text"].isUndefined() ? value[u"i"] : value[u"#text"]);
    return value.toString();
}

// a sentence's capital is no part of an English word, while German nouns keep theirs
QStringList spellings(const Dictionary::Question &question) {
    QString word = question.text.mid(question.word.from, question.word.length);
    word.replace(QChar(0x2019), QLatin1Char('\''));
    static const QRegularExpression opening(QStringLiteral(R"((?:^|[.!?…:"“«¿¡♪\n-])\s*$)")), owner(QStringLiteral("'s?$"));
    const QString small = word.toLower();
    QStringList all{word};
    if (small != word) {
        const bool shouted = word.size() > 1 && word == word.toUpper();
        const bool opens = question.lang != QLatin1String("de") && opening.match(question.text.left(question.word.from)).hasMatch()
            && word != QLatin1String("I") && !word.startsWith(QLatin1String("I'"));
        all.insert(shouted || opens ? 0 : 1, small);
    }
    if (const QString bare = QString(all.first()).remove(owner); bare != all.first() && !bare.isEmpty()) all << bare;
    return all;
}

}

bool Dictionary::mayBegin(const QString &text, qsizetype from, const QString &before, const QString &lang) {
    const QChar last = text[from - 1], first = text[from];
    if (last.isSpace() || last.isPunct()) return true;
    if (last.isDigit()) return false;
    if (lang.startsWith(QLatin1String("zh"))) return !QStringView(u"的了着著过過吗嗎吧呢啊嘛们們得地").contains(first);
    if (lang != QLatin1String("ja")) return true;
    // a phrase begins with a kanji or katakana word, or after a particle
    if (isHiragana(first)) return particles().contains(before);
    return !QStringView(u"様達的ー").contains(first) && before != QStringLiteral("お") && before != QStringLiteral("ご");
}

Dictionary::Span Dictionary::wordAt(const QString &text, int at, const QString &lang) {
    auto [from, length] = Platform::wordAt(text, at, lang);
    if (length <= 0 || lang != QLatin1String("ja")) return {from, length};
    int start = from;
    while (start > 0) {
        const auto [earlier, size] = Platform::wordAt(text, start - 1, lang);
        if (size <= 0 || mayBegin(text, start, text.mid(earlier, size), lang)) break;
        start = earlier;
    }
    int end = start;
    QList<Span> parts;
    while (end < text.size()) {
        const auto [next, size] = Platform::wordAt(text, end, lang);
        if (size <= 0 || (!parts.isEmpty() && mayBegin(text, next, text.mid(parts.last().from, parts.last().length), lang))) break;
        parts << Span{next, size};
        end = next + size;
    }
    while (parts.size() > 1) {
        const QString last = text.mid(parts.last().from, parts.last().length);
        if (!particles().contains(last) && !closings().contains(last)) break;
        parts.removeLast();
    }
    return parts.isEmpty() ? Span{from, length} : Span{start, parts.last().from + parts.last().length - start};
}

QList<Dictionary::Source> Dictionary::sourcesFor(const QString &lang, const QString &into) {
    const QString from = baseOf(lang), to = baseOf(into);
    if (from == QLatin1String("ja"))
        return to == QLatin1String("zh") ? QList{Youdao, Jisho, Wiktionary} : QList{Jisho, Youdao, Wiktionary};
    if (from == QLatin1String("zh")) return {Youdao, Wiktionary};
    if (from != QLatin1String("en")) return {Wiktionary};
    if (to == QLatin1String("zh")) return {Youdao, Wiktionary};
    return to == QLatin1String("ja") ? QList{Jisho, Wiktionary, Youdao} : QList{Wiktionary, Youdao};
}

Dictionary::Entry Dictionary::readJisho(const QJsonObject &answer, const QString &phrase, int span, bool english) {
    Entry entry;
    int words = 0;
    const QJsonArray found = answer[u"data"].toArray();
    for (qsizetype i = 0; i < found.size() && words < (english ? 6 : 3); ++i) {
        QString word, reading;
        Covered best;
        for (const QJsonValue &form : found[i][u"japanese"].toArray()) {
            const QString written = form[u"word"].toString(), read = form[u"reading"].toString();
            if (english) {
                if (word.isEmpty()) { word = written.isEmpty() ? read : written; reading = written.isEmpty() ? QString() : read; }
                continue;
            }
            const Covered asWritten = covered(written, phrase, span, i == 0), asRead = covered(read, phrase, span, i == 0);
            if (best < asWritten && !(asWritten < asRead)) { word = written; reading = read; best = asWritten; }
            else if (best < asRead) { word = read; reading = written; best = asRead; }
        }
        // later words count only if they cover the same stretch of the line
        if (english ? word.isEmpty() : best.length == 0 || (words > 0 && best.length != entry.said.length)) continue;
        QList<Sense> senses;
        for (const QJsonValue &one : found[i][u"senses"].toArray()) {
            const QStringList kinds = strings(one[u"parts_of_speech"]), notes = strings(one[u"tags"]);
            if (kinds.contains(QLatin1String("Wikipedia definition"))) continue;
            QString meaning = strings(one[u"english_definitions"]).join(QLatin1String("; "));
            if (!notes.isEmpty()) meaning += QStringLiteral(" (%1)").arg(notes.join(QLatin1String(", ")));
            if (!meaning.isEmpty()) senses << Sense{{}, {}, kinds.join(QLatin1String(", ")), meaning, {}};
        }
        if (senses.isEmpty()) continue;
        if (++words == 1 && !english) {
            entry.word = word;
            entry.reading = reading;
            entry.said = {0, best.length};
        } else {
            senses.first().word = word;
            senses.first().reading = reading;
        }
        entry.senses << senses;
    }
    return entry;
}

Dictionary::Entry Dictionary::readYoudao(const QJsonObject &answer, const QString &lang) {
    Entry entry;
    const auto word = [](const QJsonValue &part) { return part[u"word"].isArray() ? part[u"word"].toArray().first() : part[u"word"]; };
    const QString from = baseOf(lang);
    if (from == QLatin1String("ja")) {
        const QJsonValue found = word(answer[u"newjc"]);
        entry.word = found[u"head"][u"hw"].toString();
        entry.reading = found[u"head"][u"pjm"].toString();
        for (const QJsonValue &group : found[u"sense"].toArray())
            for (const QJsonValue &one : group[u"phrList"].toArray()) {
                Sense sense{{}, {}, group[u"cx"].toString(), withoutTags(one[u"jmsy"].toString()), {}};
                const QStringList said = strings(one[u"lj"]), meant = strings(one[u"ljT"]);
                for (qsizetype i = 0; i < qMin<qsizetype>(2, said.size()); ++i) sense.examples << Example{withoutTags(said[i]), withoutTags(meant.value(i))};
                if (!sense.meaning.isEmpty()) entry.senses << sense;
            }
    } else if (from == QLatin1String("en")) {
        const QJsonValue found = word(answer[u"ec"]);
        const QString phone = found[u"usphone"].toString(found[u"ukphone"].toString());
        if (!phone.isEmpty()) entry.reading = QLatin1Char('/') + phone + QLatin1Char('/');
        if (const QString base = found[u"prototype"].toString(); !base.isEmpty()) entry.form = Lookup::tr("Form of %1").arg(base);
        QList<Sense> names;
        static const QRegularExpression kind(QStringLiteral(R"(^([a-z]+\.)\s*(.*)$)"));
        for (const QJsonValue &one : found[u"trs"].toArray()) {
            const QString line = withoutTags(textIn(one[u"tr"][0][u"l"][u"i"]));
            const auto parted = kind.match(line);
            const Sense sense{{}, {}, parted.captured(1), parted.hasMatch() ? parted.captured(2) : line, {}};
            if (!sense.meaning.isEmpty()) (line.startsWith(QStringLiteral("【名】")) ? names : entry.senses) << sense;
        }
        if (entry.senses.isEmpty()) entry.senses = names;
    } else {
        const QJsonValue found = word(answer[u"ce"]);
        entry.reading = found[u"phone"].toString();
        for (const QJsonValue &one : found[u"trs"].toArray()) {
            const QJsonValue line = one[u"tr"][0][u"l"];
            if (const QString meaning = withoutTags(textIn(line[u"i"])); !meaning.isEmpty())
                entry.senses << Sense{{}, {}, line[u"pos"].toString(), meaning, {}};
        }
    }
    if (entry.senses.isEmpty())
        for (const QJsonValue &one : answer[u"web_trans"][u"web-translation"].toArray()) {
            if (one[u"@same"].toString() != QLatin1String("true")) continue;
            QStringList meanings;
            for (const QJsonValue &meaning : one[u"trans"].toArray()) meanings << withoutTags(meaning[u"value"].toString());
            meanings.removeAll(QString());
            if (!meanings.isEmpty()) entry.senses << Sense{{}, {}, {}, meanings.join(QLatin1String("; ")), {}};
        }
    if (entry.senses.isEmpty()) return {};
    for (const QJsonValue &pair : answer[u"blng_sents_part"][u"sentence-pair"].toArray())
        if (entry.examples.size() < 3)
            entry.examples << Example{withoutTags(pair[u"sentence"].toString()), withoutTags(pair[u"sentence-translation"].toString())};
    return entry;
}

Dictionary::Entry Dictionary::readWiktionary(const QJsonObject &answer, const QString &lang, QString *base) {
    static const QRegularExpression nested(QStringLiteral("<(?:ol|ul|dl)[ >].*$"), QRegularExpression::DotMatchesEverythingOption),
        formOf(QStringLiteral("form-of-definition-link.*?href=\"/wiki/([^\"#]+)"), QRegularExpression::DotMatchesEverythingOption);
    Entry entry;
    const QString code = baseOf(lang) == QLatin1String("nb") ? QStringLiteral("no") : baseOf(lang);
    QStringList forms;
    int own = 0;
    for (const QJsonValue &group : answer[code].toArray())
        for (const QJsonValue &one : group[u"definitions"].toArray()) {
            const QString html = one[u"definition"].toString(), meaning = withoutTags(QString(html).remove(nested));
            if (meaning.isEmpty()) continue;
            Sense sense{{}, {}, group[u"partOfSpeech"].toString(), meaning, {}};
            for (const QJsonValue &example : one[u"parsedExamples"].toArray()) {
                // a Chinese one is followed by its reading and its meaning in one text
                const QStringList parts = withoutTags(example[u"example"].toString()).split(QStringLiteral(" ― "));
                const QString meant = parts.size() > 1 ? parts.last() : withoutTags(example[u"translation"].toString());
                if (!parts.first().isEmpty() && sense.examples.size() < 2) sense.examples << Example{parts.first(), meant};
            }
            entry.senses << sense;
            if (const auto match = formOf.match(html); match.hasMatch())
                forms << QUrl::fromPercentEncoding(match.captured(1).toUtf8()).replace(QLatin1Char('_'), QLatin1Char(' '));
            else
                ++own;
        }
    if (base && !forms.isEmpty()) *base = forms.first();
    // with no sense of its own, the word is only a form of another
    if (own == 0 && !entry.senses.isEmpty()) entry.form = entry.senses.first().meaning;
    return entry;
}

std::optional<Dictionary::Entry> Dictionary::ask(Client &client, Source source, const Question &question) {
    const QString word = question.text.mid(question.word.from, question.word.length);
    const bool japanese = question.lang == QLatin1String("ja");
    Entry known;
    if (japanese) {
        // Jisho finds a word by any of its forms, which tells the others what to look for
        static const QRegularExpression stop(QStringLiteral(R"([\s\p{P}\p{S}])"));
        for (int from : {question.word.from, question.at}) {
            const qsizetype end = question.text.indexOf(stop, from);
            const QString phrase = question.text.mid(from, qMin<qsizetype>(20, (end < 0 ? question.text.size() : end) - from));
            const int span = question.word.from + question.word.length - from;
            const auto answer = jisho(client, phrase);
            if (!answer) {
                if (source == Jisho) return std::nullopt;
                break;
            }
            Entry entry = readJisho(*answer, phrase, span);
            entry.said.from = from;
            // the word clicked can come after the one its phrase begins with
            if (!entry.senses.isEmpty() && from + entry.said.length > question.at) {
                known = entry;
                break;
            }
            if (question.at == question.word.from) break;
        }
        if (source == Jisho) return known;
    }
    if (source == Jisho) {
        const auto answer = jisho(client, QLatin1Char('"') + spellings(question).first() + QLatin1Char('"'));
        return answer ? std::optional(readJisho(*answer, {}, 0, true)) : std::nullopt;
    }

    QStringList words = japanese ? QStringList{known.word, word} : spellings(question);
    if (question.lang.startsWith(QLatin1String("zh")) && source == Wiktionary) words << Platform::traditionalChinese(word);
    words.removeAll(QString());
    words.removeDuplicates();
    for (const QString &one : std::as_const(words)) {
        const auto answer = source == Youdao ? youdao(client, one, question.lang) : wiktionary(client, one);
        if (!answer) return std::nullopt;
        QString base;
        Entry entry = source == Youdao ? readYoudao(*answer, question.lang) : readWiktionary(*answer, question.lang, &base);
        if (entry.senses.isEmpty()) continue;
        if (!base.isEmpty() && base != one)
            if (const auto more = wiktionary(client, base)) {
                Entry of = readWiktionary(*more, question.lang);
                if (!of.senses.isEmpty()) {
                    of.senses.first().word = base;
                    entry.senses = entry.form.isEmpty() ? entry.senses + of.senses : of.senses;
                }
            }
        if (entry.word.isEmpty()) entry.word = one;
        if (entry.reading.isEmpty() && entry.word == known.word) entry.reading = known.reading;
        entry.said = known.said;
        return entry;
    }
    return Entry{};
}

QStringList Dictionary::pieces(const QString &text, int bytes) {
    QStringList pieces;
    const auto add = [&](const QString &part) {
        if (!pieces.isEmpty() && (pieces.last() + part).toUtf8().size() <= bytes) pieces.last() += part;
        else pieces << part;
    };
    const auto cut = [](const QString &whole, QTextBoundaryFinder::BoundaryType at, const auto &use) {
        QTextBoundaryFinder finder(at, whole);
        for (qsizetype from = 0, to; from < whole.size() && (to = finder.toNextBoundary()) > 0; from = to) use(whole.mid(from, to - from));
    };
    cut(text.simplified(), QTextBoundaryFinder::Sentence, [&](const QString &sentence) {
        if (sentence.toUtf8().size() <= bytes) add(sentence);
        else cut(sentence, QTextBoundaryFinder::Word, add);
    });
    return pieces;
}

QString Dictionary::translate(Client &client, const QString &text, const QString &from, const QString &into, bool *spent) {
    const auto named = [](const QString &lang) {
        return baseOf(lang) != QLatin1String("zh") ? baseOf(lang) : lang == QLatin1String("zh-Hant") ? QStringLiteral("zh-TW") : QStringLiteral("zh-CN");
    };
    const auto good = [](const QJsonObject &reply) {
        return !reply[u"quotaFinished"].toBool() && reply[u"responseStatus"].toVariant().toInt() == 200;
    };
    QStringList said;
    for (const QString &piece : pieces(text)) {
        const auto answer = answerOf(client, QStringLiteral("https://api.mymemory.translated.net/get"),
                                     {{"q", piece.trimmed()}, {"langpair", named(from) + QLatin1Char('|') + named(into)}}, {}, good);
        *spent = answer ? (*answer)[u"quotaFinished"].toBool() : client.lastStatus() == 429;
        if (!answer || !good(*answer)) return {};
        said << Html::plain((*answer)[u"responseData"][u"translatedText"].toString());
    }
    return said.join(QLatin1Char(' '));
}

Lookup::Lookup(QObject *parent) : QObject(parent) {}

Lookup::~Lookup() {
    m_cancel.cancel();
    m_runs.waitAll("a dictionary");
}

QString Lookup::family() const { return TrackLanguage::fontFamily(m_question.lang); }
QString Lookup::otherFamily() const { return TrackLanguage::fontFamily(m_otherLang); }

QVariantList Lookup::pages() const {
    QVariantList all;
    for (const Dictionary::Source source : m_sources)
        for (const Named &named : kNamed)
            if (named.source == source) all << QVariantMap{{"key", QLatin1String(named.key)}, {"label", QLatin1String(named.label)}};
    all << QVariantMap{{"key", "sentence"}, {"label", tr("Sentence")}};
    return all;
}

QVariantList Lookup::senses() const {
    QVariantList all;
    QString kind;
    int number = 0;
    const auto examples = [](const QList<Dictionary::Example> &list) {
        QVariantList rows;
        for (const auto &[text, meaning] : list) rows << QVariantMap{{"text", text}, {"meaning", meaning}};
        return rows;
    };
    for (const Dictionary::Sense &sense : m_entry.senses) {
        if (!sense.word.isEmpty()) {
            kind.clear();
            number = 0;
        }
        const QString shown = sense.kind == kind ? QString() : sense.kind;
        kind = sense.kind;
        all << QVariantMap{{"word", sense.word}, {"reading", sense.reading}, {"kind", shown}, {"number", ++number},
                           {"meaning", sense.meaning}, {"examples", examples(sense.examples)}};
    }
    return all;
}

QVariantList Lookup::examples() const {
    QVariantList rows;
    for (const auto &[text, meaning] : m_entry.examples) rows << QVariantMap{{"text", text}, {"meaning", meaning}};
    return rows;
}

bool Lookup::show(const Clicked &clicked) {
    const Dictionary::Span word = Dictionary::wordAt(clicked.text, clicked.at, clicked.lang);
    if (word.length <= 0) return false;
    m_cancel.cancel();
    m_cancel = CancelToken();
    ++m_asked;
    m_question = {clicked.text, clicked.lang, qMax(word.from, Platform::wordAt(clicked.text, clicked.at, clicked.lang).first), word};
    m_word = clicked.text.mid(word.from, word.length);
    m_slot = clicked.slot;
    m_inList = clicked.inList;
    m_other = clicked.other;
    m_otherLang = clicked.otherLang;
    const QString english = QStringLiteral("en"), own = TrackLanguage::of(Settings::instance().uiLanguage());
    m_into = {};
    for (const QString &lang : {clicked.otherLang, english, own})
        if (m_into.isEmpty() && !lang.isEmpty() && baseOf(lang) != baseOf(clicked.lang)) m_into = lang;
    m_sources = Dictionary::sourcesFor(clicked.lang, clicked.otherLang.isEmpty() ? english : clicked.otherLang);
    m_entry = {};
    m_translation.clear();
    m_trouble.clear();
    m_translating = false;
    m_searching = true;
    m_silent.reset();
    turnTo(pages().first().toMap().value(QStringLiteral("key")).toString());
    if (!std::exchange(m_open, true)) emit openChanged();
    return true;
}

void Lookup::close() {
    if (!std::exchange(m_open, false)) return;
    m_cancel.cancel();
    m_cancel = CancelToken();
    ++m_asked;
    emit openChanged();
}

void Lookup::setPage(const QString &page) {
    if (page == m_page) return;
    m_searching = false;
    turnTo(page);
}

void Lookup::step(int by) {
    const QVariantList all = pages();
    for (qsizetype i = 0; i < all.size(); ++i)
        if (all[i].toMap().value(QStringLiteral("key")).toString() == m_page && i + by >= 0 && i + by < all.size()) {
            setPage(all[i + by].toMap().value(QStringLiteral("key")).toString());
            return;
        }
}

void Lookup::retry() { turnTo(m_page); }

void Lookup::turnTo(const QString &page) {
    m_page = page;
    const auto named = std::find_if(std::begin(kNamed), std::end(kNamed), [&page](const Named &one) { return page == QLatin1String(one.key); });
    if (named != std::end(kNamed)) {
        m_state = Asking;
        m_entry.senses.clear();
        m_entry.examples.clear();
        m_entry.form.clear();
        m_runs.add(QtConcurrent::run([this, source = named->source, question = m_question, asked = m_asked, cancel = m_cancel] {
            Client client(cancel);
            const auto entry = Dictionary::ask(client, source, question);
            QMetaObject::invokeMethod(this, [this, source, entry, asked] { if (asked == m_asked) take(source, entry); }, Qt::QueuedConnection);
        }));
    }
    emit changed();
}

void Lookup::take(Dictionary::Source source, const std::optional<Dictionary::Entry> &entry) {
    if (m_page != keyOf(source)) return;
    if (entry && !entry->senses.isEmpty()) {
        const QString word = m_entry.word, reading = m_entry.reading;
        m_entry = *entry;
        if (m_entry.reading.isEmpty() && (word == m_entry.word || word.isEmpty())) m_entry.reading = reading;
        if (entry->said.length > 0) m_question.word = entry->said;
        m_state = Found;
        m_searching = false;
    } else {
        m_state = entry ? Nothing : Failed;
        if (m_searching && !entry && !m_silent) m_silent = source;
        if (const qsizetype next = m_sources.indexOf(source) + 1; m_searching && next < m_sources.size()) {
            turnTo(keyOf(m_sources[next]));
            return;
        }
        // Failed offers Retry for a dictionary that did not answer; Nothing means none has it
        if (std::exchange(m_searching, false)) {
            m_state = m_silent ? Failed : Nothing;
            m_page = keyOf(m_silent.value_or(m_sources.first()));
        }
    }
    emit changed();
}

void Lookup::translate() {
    if (m_translating || m_into.isEmpty()) return;
    m_translating = true;
    m_trouble.clear();
    emit changed();
    m_runs.add(QtConcurrent::run([this, text = m_question.text, from = m_question.lang, into = m_into, asked = m_asked, cancel = m_cancel] {
        Client client(cancel);
        bool spent = false;
        const QString meaning = Dictionary::translate(client, text, from, into, &spent);
        QMetaObject::invokeMethod(this, [this, meaning, spent, asked] {
            if (asked != m_asked) return;
            m_translating = false;
            m_translation = meaning;
            m_trouble = !meaning.isEmpty() ? QString() : spent ? tr("Today's free translations are used up") : tr("Could not translate");
            emit changed();
        }, Qt::QueuedConnection);
    }));
}

void Lookup::speak(double volume) {
    const QString lang = baseOf(m_question.lang);
    m_runs.add(QtConcurrent::run([this, word = word(), lang, volume, asked = m_asked, cancel = m_cancel] {
        Client client(cancel);
        const QMap<QString, QString> which = lang == QLatin1String("en") ? QMap<QString, QString>{{"audio", word}, {"type", "2"}}
            : QMap<QString, QString>{{"audio", word}, {"le", lang == QLatin1String("ja") ? QStringLiteral("jap") : lang}};
        const auto sound = client.getBytes(QStringLiteral("https://dict.youdao.com/dictvoice"), {}, which);
        const bool good = sound.code == 200 && sound.bytes.size() > 1000 && sound.header("Content-Type").startsWith(QLatin1String("audio"));
        QMetaObject::invokeMethod(this, [this, word, lang, volume, asked, bytes = good ? sound.bytes : QByteArray()] {
            if (asked != m_asked) return;
            if (!bytes.isEmpty()) (play ? play : &Voice::play)(bytes, volume);
            else if (!(say ? say : &Voice::say)(word, lang, volume)) emit silent();
        }, Qt::QueuedConnection);
    }));
}
