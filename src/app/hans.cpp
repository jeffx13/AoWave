#include "app/hans.h"
#include "app/settings.h"
#include "system/platform.h"
#include <QHash>
#include <QList>
#include <QtEndian>
#include <cstring>
#include <string_view>

namespace {

// Windows' table picks a rare or wrong form for the first 13 and leaves out the rest,
// variants common in Taiwan and Hong Kong text
constexpr std::u16string_view kCorrections =
    u"麼么 囉啰 懍懔 瀋沈 犛牦 絳绛 諮咨 逕径 鉅巨 鍾钟 鑑鉴 鹼碱 勣绩 "
    u"勳勋 嚐尝 塚冢 屍尸 崑昆 慾欲 昇升 燻熏 璿璇 癒愈 盃杯 紮扎 綑捆 羶膻 蒐搜 蓆席 蝨虱 蠍蝎 譁哗 谿溪 "
    u"蹟迹 鎚锤 鑪炉 陞升 頫俯 牠它 煖暖 搾榨 啗啖 珪圭 傚效 賸剩 釭缸 愒憩 濬浚 惇敦 梱捆 繙翻 瞋嗔 僞伪 "
    u"啓启 爲为 説说 閲阅 鋭锐 羣群 衆众 峯峰 牀床 綫线 衞卫 敍叙 粧妆 枱台 糉粽 糭粽 竈灶 皁皂 繮缰 蔘参 "
    u"鮎鲇 麪面 鍼针 鉢钵 齶腭 鈎钩 醖酝 藴蕴 叄叁 柺拐 嫺娴 嬀妫 潙沩";

// written once at start, before any reader
QHash<char16_t, char16_t> g_table;
bool g_patched = false;

int u16(const QByteArray &data, qint64 at) {
    return at >= 0 && at + 2 <= data.size() ? qFromBigEndian<quint16>(data.constData() + at) : 0;
}

qint64 u32(const QByteArray &data, qint64 at) {
    return at >= 0 && at + 4 <= data.size() ? qFromBigEndian<quint32>(data.constData() + at) : 0;
}

quint32 checksum(const QByteArray &data) {
    const char *bytes = data.constData();
    const qsizetype whole = data.size() & ~qsizetype(3);
    quint32 sum = 0;
    for (qsizetype at = 0; at < whole; at += 4) sum += qFromBigEndian<quint32>(bytes + at);
    char tail[4] = {};
    std::memcpy(tail, bytes + whole, size_t(data.size() - whole));
    return sum + qFromBigEndian<quint32>(tail);
}

// each character's glyph, 0 for none
using Glyphs = QList<quint16>;

// the glyphs of the font's format 4 subtable; nothing when its cmap holds another kind, which this
// rebuild would leave without the aliases
Glyphs characters(const QByteArray &font, qint64 cmap) {
    qint64 table = -1;
    for (int i = 0, count = u16(font, cmap + 2); i < count; ++i) {
        const qint64 at = cmap + u32(font, cmap + 8 + 8 * i);
        if (u16(font, at) != 4) return {};
        if (table < 0 || u16(font, cmap + 4 + 8 * i) == 3) table = at;
    }
    if (table < 0) return {};
    Glyphs glyphs(0x10000, 0);
    quint16 *glyph = glyphs.data();
    const int segments = u16(font, table + 6) / 2;
    const qint64 ends = table + 14, starts = ends + 2 * segments + 2, deltas = starts + 2 * segments,
                 ranges = deltas + 2 * segments;
    for (int s = 0; s < segments; ++s) {
        const int start = u16(font, starts + 2 * s), end = qMin(u16(font, ends + 2 * s), 0xFFFE);
        const int delta = u16(font, deltas + 2 * s), range = u16(font, ranges + 2 * s);
        for (int code = start; code <= end; ++code) {
            const int index = range ? u16(font, ranges + 2 * s + range + 2 * (code - start)) : code;
            glyph[code] = index ? quint16(index + delta) : 0;
        }
    }
    return glyphs;
}

// a format 4 subtable mapping these glyphs, or nothing when they need more than its 64 KB
QByteArray format4(const Glyphs &glyphs) {
    // no glyphs: a delta segment, whose glyphs run on from the first
    struct Segment { int start = 0, end = 0; QList<int> glyphs; };
    QList<Segment> segments;
    QList<int> codes;
    for (int code = 0; code < 0xFFFF; ++code)
        if (glyphs.at(code)) codes.append(code);
    for (qsizetype i = 0; i < codes.size();) {
        qsizetype last = i;
        // a gap of up to 3 costs less as zeros in a glyph array than as another segment
        while (last + 1 < codes.size() && codes.at(last + 1) - codes.at(last) <= 4) ++last;
        Segment pending;
        const auto flush = [&] {
            if (!pending.glyphs.isEmpty()) segments.append(std::exchange(pending, Segment{}));
        };
        for (int code = codes.at(i), end = codes.at(last); code <= end;) {
            const int glyph = glyphs.at(code);
            int run = code;
            while (glyph && run < end && glyphs.at(run + 1) == glyphs.at(run) + 1) ++run;
            if (run - code >= 3) {
                flush();
                segments.append({code, run, {}});
                code = run + 1;
                continue;
            }
            if (pending.glyphs.isEmpty()) pending.start = code;
            pending.end = code++;
            pending.glyphs.append(glyph);
        }
        flush();
        i = last + 1;
    }
    segments.append({0xFFFF, 0xFFFF, {}});

    const int count = int(segments.size());
    qsizetype arrayed = 0;
    for (const Segment &segment : std::as_const(segments)) arrayed += segment.glyphs.size();
    const qsizetype length = 16 + 8 * qsizetype(count) + 2 * arrayed;
    if (length > 0xFFFF) return {};
    QByteArray out(length, '\0');
    const auto put = [&out](qsizetype at, int value) { qToBigEndian<quint16>(quint16(value), out.data() + at); };
    int power = 1, log = 0;
    while (power * 2 <= count) {
        power *= 2;
        ++log;
    }
    put(0, 4);
    put(2, int(length));
    put(6, 2 * count);
    put(8, 2 * power);
    put(10, log);
    put(12, 2 * count - 2 * power);
    const qsizetype ends = 14, starts = ends + 2 * count + 2, deltas = starts + 2 * count, ranges = deltas + 2 * count;
    qsizetype glyphAt = ranges + 2 * count;
    for (int s = 0; s < count; ++s) {
        const Segment &segment = segments.at(s);
        put(ends + 2 * s, segment.end);
        put(starts + 2 * s, segment.start);
        if (segment.glyphs.isEmpty()) {
            // the last segment maps 0xFFFF to glyph 0, as the format asks
            put(deltas + 2 * s, segment.start == 0xFFFF ? 1 : glyphs.at(segment.start) - segment.start);
            continue;
        }
        put(ranges + 2 * s, int(glyphAt - (ranges + 2 * s)));
        for (const int glyph : segment.glyphs) {
            put(glyphAt, glyph);
            glyphAt += 2;
        }
    }
    return out;
}

}

QByteArray Hans::adopt(const QByteArray &font, bool simplify) {
    g_table.clear();
    g_patched = false;
    qint64 cmapRecord = -1, head = -1;
    for (qint64 entry = 12; entry < 12 + 16 * qint64(u16(font, 4)) && entry + 16 <= font.size(); entry += 16) {
        const QByteArrayView tag(font.constData() + entry, 4);
        if (tag == "cmap") cmapRecord = entry;
        else if (tag == "head") head = u32(font, entry + 8);
    }
    if (cmapRecord < 0 || head < 0) return font;
    const Glyphs glyphs = characters(font, u32(font, cmapRecord + 8));
    if (glyphs.isEmpty()) return font;

    QString missing;
    for (const auto &[first, last] : {std::pair{0x3400, 0x4DBF}, std::pair{0x4E00, 0x9FFF}, std::pair{0xF900, 0xFAFF}})
        for (int code = first; code <= last; ++code)
            if (!glyphs.at(code)) missing.append(QChar(code));
    const QString simplified = Platform::simplifiedChinese(missing);
    if (simplified.size() == missing.size())
        for (qsizetype i = 0; i < missing.size(); ++i)
            if (simplified.at(i) != missing.at(i) && glyphs.at(simplified.at(i).unicode()))
                g_table.insert(missing.at(i).unicode(), simplified.at(i).unicode());
    for (qsizetype i = 0; i + 1 < qsizetype(kCorrections.size()); ++i) {
        if (kCorrections[size_t(i)] == u' ') continue;
        const char16_t from = kCorrections[size_t(i)], to = kCorrections[size_t(++i)];
        if (!glyphs.at(from) && glyphs.at(to)) g_table.insert(from, to);
    }
    if (!simplify || g_table.isEmpty()) return font;

    Glyphs merged = glyphs;
    for (auto it = g_table.cbegin(); it != g_table.cend(); ++it) merged[it.key()] = glyphs.at(it.value());
    const QByteArray subtable = format4(merged);
    if (subtable.isEmpty()) return font;
    // both of the font's Unicode records read the one subtable
    QByteArray cmap(20, '\0');
    constexpr std::pair<int, int> kHeader[] = {{2, 2}, {6, 3}, {10, 20}, {12, 3}, {14, 1}, {18, 20}};
    for (const auto &[at, value] : kHeader) qToBigEndian<quint16>(quint16(value), cmap.data() + at);
    cmap += subtable;

    // appended whole and pointed to, leaving the old table unread where it was
    QByteArray out = font;
    out.append(QByteArray(-out.size() & 3, '\0'));
    const qint64 offset = out.size();
    out += cmap;
    out.append(QByteArray(-out.size() & 3, '\0'));
    const auto put32 = [&out](qint64 at, quint32 value) { qToBigEndian<quint32>(value, out.data() + at); };
    put32(cmapRecord + 4, checksum(cmap));
    put32(cmapRecord + 8, quint32(offset));
    put32(cmapRecord + 12, quint32(cmap.size()));
    put32(head + 8, 0);
    put32(head + 8, 0xB1B0AFBAu - checksum(out));
    g_patched = true;
    return out;
}

QString Hans::fold(const QString &text) {
    QString out;
    for (qsizetype i = 0; i < text.size(); ++i) {
        const char16_t c = text.at(i).unicode();
        if (c < 0x3400) continue;
        const auto found = g_table.constFind(c);
        if (found == g_table.cend()) continue;
        if (out.isNull()) out = text;
        out[i] = QChar(*found);
    }
    return out.isNull() ? text : out;
}

bool Hans::patched() {
    return g_patched;
}

bool Hans::simplifying() {
    return g_patched && Settings::instance().appFont().isEmpty();
}
