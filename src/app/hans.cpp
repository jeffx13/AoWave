#include "app/hans.h"
#include "app/logger.h"
#include "app/settings.h"
#include "system/platform.h"
#include <QFile>
#include <QFontDatabase>
#include <QHash>
#include <limits>
#include <string_view>

namespace {

// Windows' table gets the first 13 wrong and lacks the rest, common in Taiwan and Hong Kong
constexpr std::u16string_view kCorrections =
    u"麼么 囉啰 懍懔 瀋沈 犛牦 絳绛 諮咨 逕径 鉅巨 鍾钟 鑑鉴 鹼碱 勣绩 "
    u"勳勋 嚐尝 塚冢 屍尸 崑昆 慾欲 昇升 燻熏 璿璇 癒愈 盃杯 紮扎 綑捆 羶膻 蒐搜 蓆席 蝨虱 蠍蝎 譁哗 谿溪 "
    u"蹟迹 鎚锤 鑪炉 陞升 頫俯 牠它 煖暖 搾榨 啗啖 珪圭 傚效 賸剩 釭缸 愒憩 濬浚 惇敦 梱捆 繙翻 瞋嗔 僞伪 "
    u"啓启 爲为 説说 閲阅 鋭锐 羣群 衆众 峯峰 牀床 綫线 衞卫 敍叙 粧妆 枱台 糉粽 糭粽 竈灶 皁皂 繮缰 蔘参 "
    u"鮎鲇 麪面 鍼针 鉢钵 齶腭 鈎钩 醖酝 藴蕴 叄叁 柺拐 嫺娴 嬀妫 潙沩";

// characters of the mainland's GB2312 set stay as they are, 著, 乾 and 後 among them
const QHash<char16_t, char16_t> &simplifiedForms() {
    static const QHash<char16_t, char16_t> made = [] {
        QString traditional;
        for (const auto &[first, last] : {std::pair{0x3400, 0x4DBF}, std::pair{0x4E00, 0x9FFF}, std::pair{0xF900, 0xFAFF}})
            for (int code = first; code <= last; ++code)
                if (!Platform::isGb2312(char16_t(code))) traditional.append(QChar(code));
        QHash<char16_t, char16_t> forms;
        const QString simplified = Platform::simplifiedChinese(traditional);
        if (simplified.size() == traditional.size())
            for (qsizetype i = 0; i < traditional.size(); ++i)
                if (simplified.at(i) != traditional.at(i) && Platform::isGb2312(simplified.at(i).unicode()))
                    forms.insert(traditional.at(i).unicode(), simplified.at(i).unicode());
        for (qsizetype i = 0; i + 1 < qsizetype(kCorrections.size()); i += 3)
            forms.insert(kCorrections[size_t(i)], kCorrections[size_t(i) + 1]);
        return forms;
    }();
    return made;
}

}

// the file as Windows maps it, for good; Qt would read it into memory three times
static QByteArray mapped(const QString &path) {
    auto *file = new QFile(path);
    uchar *bytes = file->open(QIODevice::ReadOnly) ? file->map(0, file->size()) : nullptr;
    if (!bytes) return {};
    // a count below zero never asks for a copy of its own, which fromRawData does
    static QTypedArrayData<char> shared;
    shared.ref_.storeRelaxed(std::numeric_limits<int>::min() / 2);
    return QByteArray(QByteArray::DataPointer(&shared, reinterpret_cast<char *>(bytes), file->size()));
}

QString Hans::family(bool simplify) {
    static const QStringList faces = [] {
        const QString file = Settings::toolPath(QStringLiteral("AoWave.ttc"));
        const QStringList found = QFontDatabase::applicationFontFamilies(QFontDatabase::addApplicationFontFromData(mapped(file)));
        if (found.isEmpty()) logError() << "Fonts" << "could not read" << file;
        return found;
    }();
    const QString name = QString::fromLatin1(simplify ? kSimplifiedFamily : kFamily);
    return faces.contains(name) ? name : QStringLiteral("Microsoft YaHei UI");
}

QString Hans::fold(const QString &text) {
    QString out;
    for (qsizetype i = 0; i < text.size(); ++i) {
        const char16_t c = text.at(i).unicode();
        if (c < 0x3400) continue;
        const auto &forms = simplifiedForms();
        const auto found = forms.constFind(c);
        if (found == forms.cend()) continue;
        if (out.isNull()) out = text;
        out[i] = QChar(*found);
    }
    return out.isNull() ? text : out;
}

bool Hans::simplifying() {
    return Settings::instance().simplifyChinese() && Settings::instance().appFont().isEmpty();
}
