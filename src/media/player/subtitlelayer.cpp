#include "media/player/subtitlelayer.h"
#include "app/settings.h"
#include "media/player/lookup.h"
#include "system/platform.h"
#include <QGlyphRun>
#include <QHoverEvent>
#include <QMouseEvent>
#include <QPainter>
#include <QPainterPath>
#include <QQuickWindow>
#include <QRawFont>
#include <QRegularExpression>
#include <QSGImageNode>
#include <QTextLayout>
#include <algorithm>
#include <cmath>
#include <vector>

namespace {

// laid out at one size and scaled as shapes, so the window's size never rewraps words
constexpr double kEm = 100, kRow = 1.33 * kEm, kAscent = 1.08 * kEm;
constexpr double kEdge = 34;
// share of the picture's width one row may take
constexpr double kWidest = 0.9;

QFont fontFor(const QString &lang, const QString &own, bool bold) {
    const QString named = TrackLanguage::fontFamily(lang);
    QStringList families;
    if (!own.isEmpty()) families << own;
    if (!named.isEmpty()) families << named;
    families << QStringLiteral("Segoe UI");
    QFont font;
    font.setFamilies(families);
    font.setPixelSize(int(kEm));
    // of the East Asian ones only the Japanese has a weight between plain and bold
    const bool half = own.isEmpty() && (named.isEmpty() || lang == QLatin1String("ja"));
    font.setWeight(bold ? QFont::Bold : half ? QFont::DemiBold : QFont::Normal);
    font.setHintingPreference(QFont::PreferNoHinting);
    return font;
}

int fill(QTextLayout &layout, double width, double first = 0) {
    layout.beginLayout();
    int rows = 0;
    for (QTextLine line = layout.createLine(); line.isValid(); line = layout.createLine(), ++rows)
        line.setLineWidth(rows == 0 && first > 0 ? first : width);
    layout.endLayout();
    return rows;
}

// width of the first of two rows broken near the middle, best after a comma
double firstOfTwo(QTextLayout &layout, const QString &lang, double width) {
    const QString text = layout.text();
    if (text.isRightToLeft()) return 0;
    layout.beginLayout();
    QTextLine line = layout.createLine();
    line.setLineWidth(1e6);
    layout.endLayout();
    const double whole = line.naturalTextWidth();
    double first = 0, least = 1;
    QString word;
    for (int at = 0; at < text.size();) {
        const auto [from, length] = Platform::wordAt(text, at, lang);
        at = qMax(at + 1, length > 0 ? from + length : 0);
        if (length <= 0) continue;
        const QString last = std::exchange(word, text.mid(from, length));
        if (from <= 0 || !Dictionary::mayBegin(text, from, last, lang)) continue;
        const double x = line.cursorToX(from);
        if (x > width || whole - x > width) continue;
        qsizetype before = from - 1;
        while (before > 0 && text[before].isSpace()) --before;
        const bool paused = QStringView(u",.;:!?…、。，．；：！？」』）)").contains(text[before]);
        const double off = std::abs(x / whole - 0.5) - (paused ? 0.2 : 0);
        if (off < least) { least = off; first = x + 0.5; }
    }
    return first;
}

// each break becomes one character, so a word keeps its place in the text
QString joined(QString text, const QString &lang) {
    const bool spaced = lang != QLatin1String("ja") && !lang.startsWith(QLatin1String("zh"));
    for (qsizetype at = text.indexOf(QLatin1Char('\n')); at >= 0; at = text.indexOf(QLatin1Char('\n'), at)) {
        const bool paused = at > 0 && QStringView(u"、。，．；：！？…」』）　").contains(text[at - 1]);
        text[at] = !spaced && paused ? QChar(0x200B) : QChar(u' ');
    }
    return text;
}

std::shared_ptr<QTextLayout> laidOut(const Cue &cue, const QString &lang, const QFont &font, double width) {
    auto layout = std::make_shared<QTextLayout>(QString(cue.text).replace(QLatin1Char('\n'), QChar(QChar::LineSeparator)), font);
    QTextOption option;
    option.setWrapMode(QTextOption::WrapAtWordBoundaryOrAnywhere);
    option.setUseDesignMetrics(true);
    layout->setTextOption(option);
    QList<QTextLayout::FormatRange> formats;
    for (const auto &[from, length] : cue.italics) {
        QTextLayout::FormatRange range{from, length, {}};
        range.format.setFontItalic(true);
        formats << range;
    }
    layout->setFormats(formats);
    int rows = fill(*layout, width);
    // a row that names another speaker, or sings on, stays one of its own
    static const QRegularExpression speakers(QStringLiteral(R"(\n\s*[-‐–—―－>＞♪♫(（\[【＜≪])"));
    const int breaks = int(cue.text.count(QLatin1Char('\n')));
    if ((breaks == 0 && rows == 1) || speakers.match(cue.text).hasMatch()) return layout;
    // the file's own breaks were made for another width, and count only where no row is saved
    if (breaks > 0) {
        const QString own = layout->text();
        layout->setText(joined(cue.text, lang));
        const int whole = fill(*layout, width);
        if (whole > breaks && rows <= breaks + 1) {
            layout->setText(own);
            fill(*layout, width);
            return layout;
        }
        rows = whole;
        if (rows == 1) return layout;
    }
    if (rows == 2)
        if (const double first = firstOfTwo(*layout, lang, width); first > 0 && fill(*layout, width, first) == 2) return layout;
    // narrows the width while the row count holds, so the rows come out even
    double low = width / rows, high = width;
    for (int i = 0; i < 9; ++i) {
        const double middle = (low + high) / 2;
        (fill(*layout, middle) > rows ? low : high) = middle;
    }
    fill(*layout, high);
    return layout;
}

bool isColoured(const QRawFont &font) { return !font.fontTable("COLR").isEmpty() || !font.fontTable("CBDT").isEmpty(); }

void collect(const QList<QGlyphRun> &runs, QPointF at, QPainterPath &letters, QList<std::pair<QPointF, QGlyphRun>> *coloured) {
    for (const QGlyphRun &run : runs) {
        const QRawFont font = run.rawFont();
        if (isColoured(font)) {
            if (coloured) coloured->append({at, run});
            continue;
        }
        const QList<quint32> glyphs = run.glyphIndexes();
        const QList<QPointF> positions = run.positions();
        for (qsizetype i = 0; i < glyphs.size(); ++i) letters.addPath(font.pathForGlyph(glyphs[i]).translated(positions[i] + at));
    }
}

void blur(QImage &image, int radius) {
    const int width = image.width(), height = image.height();
    if (radius < 1 || width == 0 || height == 0) return;
    std::vector<QRgb> line(size_t(qMax(width, height)));
    const auto pass = [&](QRgb *data, int count, int step) {
        for (int i = 0; i < count; ++i) line[size_t(i)] = data[i * step];
        const int window = 2 * radius + 1;
        int sum[4] = {};
        const auto add = [&](int at, int sign) {
            if (at < 0 || at >= count) return;
            const QRgb c = line[size_t(at)];
            sum[0] += sign * qAlpha(c); sum[1] += sign * qRed(c); sum[2] += sign * qGreen(c); sum[3] += sign * qBlue(c);
        };
        for (int i = 0; i < radius; ++i) add(i, 1);
        for (int i = 0; i < count; ++i) {
            add(i + radius, 1);
            add(i - radius - 1, -1);
            data[i * step] = qRgba(sum[1] / window, sum[2] / window, sum[3] / window, sum[0] / window);
        }
    };
    auto *bits = reinterpret_cast<QRgb *>(image.bits());
    const int stride = int(image.bytesPerLine() / 4);
    for (int round = 0; round < 3; ++round) {
        for (int y = 0; y < height; ++y) pass(bits + y * stride, width, 1);
        for (int x = 0; x < width; ++x) pass(bits + x, height, stride);
    }
}

}

SubtitleFrame SubtitleFrame::plain() {
    const Settings &settings = Settings::instance();
    SubtitleFrame frame;
    frame.font = settings.subFont();
    frame.bold = settings.subBold();
    frame.size = settings.subFontSize();
    frame.pos = settings.subPos();
    frame.box = settings.subBackground();
    frame.lines[0].color = QColor(settings.subColor());
    frame.lines[0].outline = settings.subOutline();
    frame.lines[0].shadow = settings.subShadow();
    frame.lines[1].color = QColor(settings.subSecondColor());
    frame.lines[1].scale = settings.subSecondSize() / 100.0;
    // smaller letters with a full outline fill up
    frame.lines[1].outline = frame.lines[0].outline * (1 + frame.lines[1].scale) / 2;
    frame.lines[1].shadow = frame.lines[0].shadow * (1 + frame.lines[1].scale) / 2;
    return frame;
}

SubtitleFrame SubtitleFrame::of(const Subtitles &subtitles) {
    SubtitleFrame frame = plain();
    if (!subtitles.visible()) return frame;
    for (int i = 0; i < 2; ++i) {
        const Subtitle *row = subtitles.at(i);
        if (!row) continue;
        frame.lines[i].cues = subtitles.now(i);
        frame.lines[i].lang = row->lang;
    }
    frame.raised = subtitles.pictured();
    frame.two = subtitles.two() && !subtitles.pictured();
    frame.veiled = subtitles.veiled();
    return frame;
}

SubtitlePicture::SubtitlePicture(const SubtitleFrame &frame, QSizeF size, double unit, double scale)
    : m_frame(frame), m_size(size), m_unit(unit), m_scale(scale) {
    const double em = letter();
    for (int slot = 0; slot < 2; ++slot) {
        const SubtitleFrame::Line &line = frame.lines[size_t(slot)];
        for (const bool top : {false, true}) {
            Block block{slot, top, em * line.scale, 0, 0, {}};
            const double width = kWidest * size.width() * frame.across * kEm / block.em;
            for (const Cue &cue : line.cues) {
                if (cue.top != top || width <= 0) continue;
                const QString lang = line.lang.isEmpty() ? Cues::scriptLanguage({cue}) : line.lang;
                Paragraph paragraph{laidOut(cue, lang, fontFor(lang, frame.font, frame.bold), width), cue.text};
                for (int i = 0; i < paragraph.layout->lineCount(); ++i)
                    block.width = qMax(block.width, paragraph.layout->lineAt(i).naturalTextWidth());
                block.rows += paragraph.layout->lineCount();
                // the first line grows upward and the second downward, so what is there stays where it is
                if (slot == 0 && !top) block.paragraphs.prepend(paragraph);
                else                   block.paragraphs.append(paragraph);
            }
            if (block.rows > 0) m_blocks << block;
        }
    }
}

SubtitlePicture::~SubtitlePicture() = default;

// libass counts a font's size as a row of Arial's
double SubtitlePicture::letter() const { return qMax(m_frame.size / 1.117 * m_unit, 11.0); }

double SubtitlePicture::margin(const Block &block) const {
    const SubtitleFrame::Line &line = m_frame.lines[size_t(block.slot)];
    return std::ceil((line.outline + line.shadow) * m_unit + 0.4 * block.em) + 1;
}

int SubtitlePicture::rowsOf(int slot, bool top) const {
    for (const Block &block : m_blocks)
        if (block.slot == slot && block.top == top) return block.rows;
    return 0;
}

double SubtitlePicture::height() const {
    double sum = 0;
    for (const Block &block : m_blocks) sum += block.rows * kRow / kEm * block.em;
    return sum;
}

double SubtitlePicture::foot() const {
    if (m_frame.pos < 80) return 0;
    const double em = letter(), row = em * kRow / kEm;
    const double both = 2 * row * (m_frame.two ? 1 + m_frame.lines[1].scale : 1) + (m_frame.two ? 0.06 * em : 0);
    return both + m_size.height() * (100 - m_frame.pos) / 100;
}

QRectF SubtitlePicture::place(int index, const SubtitleCover &cover) const {
    const Block &block = m_blocks[index];
    const double em = letter(), row = em * kRow / kEm, gap = 0.06 * em;
    const double second = row * m_frame.lines[1].scale, high = block.rows * kRow / kEm * block.em, tall = m_size.height();
    double y = 0, shrunk = 1, aside = 0;
    double widest = 0;
    for (const Block &one : m_blocks) widest = one.top != block.top ? widest : qMax(widest, one.width * one.em / kEm + 2 * margin(one));
    const double middle = m_size.width() / 2;
    const bool behind = cover.top > 0 && middle + widest / 2 > cover.left && middle - widest / 2 < cover.right;
    const bool midFree = cover.left > middle || cover.right < middle;
    const auto stepAside = [&] {
        const double space = 4 * m_unit, room = (cover.left > middle ? cover.left : m_size.width() - cover.right) - 2 * space;
        shrunk = qMin(1.0, room / widest);
        aside = cover.left > middle ? qMin(0.0, cover.left - space - middle - widest * shrunk / 2)
                                    : qMax(0.0, cover.right + space - middle + widest * shrunk / 2);
    };
    if (m_frame.stacked) {
        y = block.slot == 1 ? rowsOf(0, false) * row + gap : 0;
    } else if (block.top) {
        y = kEdge * m_unit + (block.slot == 1 ? rowsOf(0, true) * row + gap : 0);
        if (behind && midFree && y + high > cover.top && y < cover.bottom) stepAside();
    } else {
        const int below = m_frame.two ? rowsOf(1, false) : 0;
        const double upper = m_frame.two ? rowsOf(0, false) * row : high, needed = upper + (m_frame.two ? gap + below * second : 0);
        double base = tall * m_frame.pos / 100.0, rest = tall * 0.985, top = 4 * m_unit;
        if (m_frame.raised) {
            // clear of two rows of mpv's own subtitle, with Position moving them from there
            const double filled = tall * m_frame.filled, higher = 0.14 * filled + (tall - filled) / 2;
            base -= higher;
            rest -= higher;
        }
        double floor = cover.lift > 0 ? tall - cover.lift - 12 * m_unit : tall;
        if (behind) {
            const double under = cover.bottom + 2 * m_unit, usual = 2 * row + (m_frame.two ? gap + 2 * second : 0);
            // by what two rows of each need, or the side changes from line to line
            if (!m_frame.raised && under + 0.6 * usual <= floor) top = under;
            else if (midFree) stepAside();
            else floor = cover.top - 2 * m_unit;
            // a panel can be seen through, so nothing may stay behind it
            shrunk = qMin(shrunk, (floor - top) / needed);
            if (shrunk < 0.4) return {};
        }
        // where the upper one ends, with room for the lower one, which may be silent now
        double end = qMin(base, qMin(rest, floor));
        if (m_frame.two) end = qMin(qMin(base - second, rest - qMax(1, below) * second), floor - qMax(1, below) * second) - gap;
        // a black bar high enough takes the second line; empty is a row's unfilled top
        const double bar = tall * (1 - m_frame.filled) / 2, foot = tall - bar, empty = 0.15 * second;
        const double under = foot + qMin((bar - second - empty) / 2, 0.3 * second);
        const bool barred = m_frame.two && !m_frame.raised && bar >= second - empty;
        if (barred) end = qMin(foot - qMax(0.0, 90.0 - m_frame.pos) / 100 * tall, qMin(rest, floor) - qMax(1, below) * second) - gap;
        end = qMax(top + upper, end);
        y = m_frame.two && block.slot == 1 ? end + gap : end - high;
        if (barred && block.slot == 1 && below == 1 && m_frame.pos >= 90 && under + second <= floor) y = qMax(y, under);
        // beside a panel the last row stays at its height, else the first one does
        const double fixed = aside != 0 ? end + (m_frame.two ? gap + below * second : 0) : top;
        y = fixed + (y - fixed) * shrunk;
    }
    const double pad = margin(block) * shrunk, wide = block.width * block.em / kEm * shrunk;
    const auto whole = [this](double value) { return std::round(value * m_scale) / m_scale; };
    return {whole((m_size.width() - wide) / 2 - pad + aside), whole(y - pad), std::ceil((wide + 2 * pad) * m_scale) / m_scale,
            std::ceil((high * shrunk + 2 * pad) * m_scale) / m_scale};
}

QImage SubtitlePicture::draw(int index, const SubtitleWord &lit, const QColor &litColor) const {
    const Block &block = m_blocks[index];
    const SubtitleFrame::Line &look = m_frame.lines[size_t(block.slot)];
    const QRectF at = place(index);
    const double pad = margin(block), zoom = block.em / kEm;
    QImage image((at.size() * m_scale).toSize(), QImage::Format_ARGB32_Premultiplied);
    image.fill(Qt::transparent);

    QPainterPath letters, word, box;
    letters.setFillRule(Qt::WindingFill);
    word.setFillRule(Qt::WindingFill);
    box.setFillRule(Qt::WindingFill);
    QList<std::pair<QPointF, QGlyphRun>> coloured;
    double y = 0;
    for (qsizetype p = 0; p < block.paragraphs.size(); ++p) {
        const QTextLayout &layout = *block.paragraphs[p].layout;
        for (int i = 0; i < layout.lineCount(); ++i, y += kRow) {
            const QTextLine line = layout.lineAt(i);
            const QRectF said = line.naturalTextRect();
            // fonts differ in how high they stand, the rows do not
            const QPointF from((block.width - said.width()) / 2 - said.x(), y + kAscent - line.y() - line.ascent());
            collect(line.glyphRuns(), from, letters, &coloured);
            if (m_frame.box > 0) box.addRect(QRectF((block.width - said.width()) / 2, y, said.width(), kRow).adjusted(-22, 0, 22, 0));
            if (lit.block == index && lit.paragraph == p) {
                collect(line.glyphRuns(lit.from, lit.length), from, word, nullptr);
                const int first = qMax(lit.from, line.textStart()), last = qMin(lit.from + lit.length, line.textStart() + line.textLength());
                if (first < last) {
                    const double one = line.cursorToX(first), other = line.cursorToX(last);
                    word.addRect(from.x() + qMin(one, other), y + kAscent + 12, std::abs(other - one), 5);
                }
            }
        }
    }

    QPainter painter(&image);
    painter.setRenderHint(QPainter::Antialiasing);
    painter.scale(m_scale, m_scale);
    painter.translate(pad, pad);
    painter.scale(zoom, zoom);
    const QPen edge(Qt::black, 2 * look.outline * m_unit / zoom, Qt::SolidLine, Qt::RoundCap, Qt::RoundJoin);
    if (look.shadow > 0) {
        const double by = look.shadow * m_unit / zoom;
        painter.translate(by, by);
        painter.setPen(look.outline > 0 ? edge : QPen(Qt::NoPen));
        painter.setBrush(Qt::black);
        painter.drawPath(letters);
        painter.translate(-by, -by);
        // fades the whole shadow once, where an outline over its letter would count twice
        painter.setCompositionMode(QPainter::CompositionMode_DestinationIn);
        painter.fillRect(QRectF(-pad / zoom, -pad / zoom, at.width() / zoom, at.height() / zoom), QColor(0, 0, 0, 176));
    }
    if (m_frame.box > 0) {
        painter.setCompositionMode(QPainter::CompositionMode_DestinationOver);
        painter.fillPath(box, QColor(0, 0, 0, qRound(m_frame.box * 2.55)));
    }
    painter.setCompositionMode(QPainter::CompositionMode_SourceOver);
    if (look.outline > 0) painter.strokePath(letters, edge);
    painter.fillPath(letters, look.color);
    for (const auto &[from, run] : std::as_const(coloured)) painter.drawGlyphRun(from, run);
    if (!word.isEmpty()) painter.fillPath(word, litColor);
    painter.end();
    if (m_frame.veiled && block.slot == 1) blur(image, qRound(0.3 * block.em * m_scale));
    return image;
}

std::optional<SubtitleWord> SubtitlePicture::wordAt(QPointF point, const SubtitleCover &cover) const {
    for (int b = 0; b < blocks(); ++b) {
        const Block &block = m_blocks[b];
        if (m_frame.veiled && block.slot == 1) continue;
        const double pad = margin(block), zoom = block.em / kEm;
        const QRectF at = place(b, cover);
        const QPointF in = (point - at.topLeft() - QPointF(pad, pad)) / zoom;
        if (at.isEmpty() || in.y() < 0 || in.y() >= block.rows * kRow) continue;
        double y = 0;
        for (qsizetype p = 0; p < block.paragraphs.size(); ++p) {
            const Paragraph &paragraph = block.paragraphs[p];
            for (int i = 0; i < paragraph.layout->lineCount(); ++i, y += kRow) {
                if (in.y() < y || in.y() >= y + kRow) continue;
                const QTextLine line = paragraph.layout->lineAt(i);
                const QRectF said = line.naturalTextRect();
                const double x = in.x() - (block.width - said.width()) / 2 + said.x();
                if (x < said.left() || x > said.right()) return std::nullopt;
                const int over = line.xToCursor(x, QTextLine::CursorOnCharacter);
                const auto [from, length] = Dictionary::wordAt(paragraph.text, over, m_frame.lines[size_t(block.slot)].lang);
                return length > 0 ? std::optional(SubtitleWord{b, int(p), from, length, over}) : std::nullopt;
            }
        }
    }
    return std::nullopt;
}

std::optional<SubtitleWord> SubtitlePicture::find(int slot, const QString &text, int from, int length) const {
    for (int b = 0; b < blocks(); ++b)
        for (qsizetype p = 0; p < m_blocks[b].paragraphs.size(); ++p)
            if (m_blocks[b].slot == slot && m_blocks[b].paragraphs[p].text == text) return SubtitleWord{b, int(p), from, length, from};
    return std::nullopt;
}

QRectF SubtitlePicture::rectOf(const SubtitleWord &word, const SubtitleCover &cover) const {
    const Block &block = m_blocks[word.block];
    const QTextLayout &layout = *block.paragraphs[word.paragraph].layout;
    const QTextLine line = layout.lineForTextPosition(word.from);
    const QRectF at = place(word.block, cover), said = line.naturalTextRect();
    const double zoom = block.em / kEm, pad = margin(block), start = (block.width - said.width()) / 2 - said.x();
    const double one = line.cursorToX(word.from), other = line.cursorToX(qMin(word.from + word.length, line.textStart() + line.textLength()));
    double rows = line.lineNumber();
    for (int p = 0; p < word.paragraph; ++p) rows += block.paragraphs[p].layout->lineCount();
    return {at.x() + pad + (start + qMin(one, other)) * zoom, at.y() + pad + rows * kRow * zoom, std::abs(other - one) * zoom, kRow * zoom};
}

QString SubtitlePicture::textOf(const SubtitleWord &word) const { return m_blocks[word.block].paragraphs[word.paragraph].text; }

void SubtitlePicture::paintOn(QImage &picture, const SubtitleFrame &frame) {
    const SubtitlePicture lines(frame, picture.size(), qMin(picture.height() / 720.0, picture.width() / 960.0), 1);
    QPainter painter(&picture);
    for (int i = 0; i < lines.blocks(); ++i) painter.drawImage(lines.place(i).topLeft(), lines.draw(i));
}

SubtitleLayer::SubtitleLayer(QQuickItem *parent) : QQuickItem(parent) {
    setFlag(ItemHasContents);
    setAcceptedMouseButtons(Qt::LeftButton);
    setAcceptHoverEvents(true);
    setCursor(Qt::PointingHandCursor);
    const Settings &settings = Settings::instance();
    for (const auto changed : {&Settings::subStyleChanged, &Settings::subFontSizeChanged, &Settings::subPosChanged})
        connect(&settings, changed, this, &SubtitleLayer::contentChanged);
    connect(this, &SubtitleLayer::contentChanged, this, [this] { m_picture.reset(); polish(); });
    connect(this, &SubtitleLayer::liftChanged, this, &QQuickItem::update);
    connect(this, &SubtitleLayer::liftChanged, this, &SubtitleLayer::askedChanged);
    connect(this, &SubtitleLayer::awakeChanged, this, [this] { if (!m_awake) light({}); });
}

SubtitleLayer::~SubtitleLayer() = default;

void SubtitleLayer::setSubtitles(Subtitles *subtitles) {
    if (m_subtitles == subtitles) return;
    if (m_subtitles) {
        m_subtitles->disconnect(this);
        m_subtitles->lookup()->disconnect(this);
    }
    m_subtitles = subtitles;
    if (subtitles) {
        for (const auto changed : {&Subtitles::nowChanged, &Subtitles::slotsChanged, &Subtitles::visibleChanged, &Subtitles::blurredChanged})
            connect(subtitles, changed, this, &SubtitleLayer::contentChanged);
        for (const auto changed : {&Lookup::openChanged, &Lookup::changed})
            connect(subtitles->lookup(), changed, this, [this] { light(m_hovered); });
    }
    emit subtitlesChanged();
    emit contentChanged();
}

void SubtitleLayer::updatePolish() {
    // a sample is as tall as it turns out
    if (m_picture || width() <= 0 || (height() <= 0 && m_sample.isEmpty()) || !window()) return;
    SubtitleFrame frame = SubtitleFrame::plain();
    double unit = qMin(height() / 720, width() / 960);
    if (!m_sample.isEmpty()) {
        unit = m_sampleUnit;
        frame.stacked = true;
        for (qsizetype i = 0; i < qMin<qsizetype>(2, m_sample.size()); ++i)
            if (!m_sample[i].isEmpty()) frame.lines[size_t(i)].cues = {{0, 1, m_sample[i]}};
    } else if (m_subtitles) {
        frame = SubtitleFrame::of(*m_subtitles);
        if (m_pictureAspect > 0) {
            const double wide = m_pictureAspect / (width() / height());
            frame.filled = qMin(1.0, m_pictureZoom * qMin(1.0, 1 / wide));
            frame.across = qMin(1.0, m_pictureZoom * qMin(1.0, wide));
        }
        if (m_firstOnly && frame.two) {
            frame.lines[1].cues.clear();
            frame.two = false;
        }
    }
    m_picture = std::make_unique<SubtitlePicture>(frame, size(), unit, window()->effectiveDevicePixelRatio());
    m_hovered = {};
    m_lit = askedWord().value_or(SubtitleWord{});
    if (!m_sample.isEmpty()) setImplicitHeight(m_picture->height());
    const double rows = m_subtitles && m_subtitles->visible() && m_subtitles->first()->trackId() != 0 ? m_picture->foot() : 0;
    if (std::exchange(m_rows, rows) != rows) emit rowsChanged();
    redraw();
    emit askedChanged();
}

std::optional<SubtitleWord> SubtitleLayer::askedWord() const {
    const Lookup *lookup = m_picture && m_subtitles ? m_subtitles->lookup() : nullptr;
    if (!lookup || !lookup->isOpen() || lookup->inList()) return std::nullopt;
    return m_picture->find(lookup->slot(), lookup->sentence(), lookup->from(), lookup->length());
}

QRectF SubtitleLayer::asked() const {
    const auto word = askedWord();
    if (!word) return {};
    QRectF at = m_picture->rectOf(*word, m_cover);
    const bool below = at.center().y() > height() / 2;
    for (const QRectF &one : places())
        if (!one.isEmpty() && (one.center().y() > height() / 2) == below) {
            at.setTop(qMin(at.top(), one.top()));
            at.setBottom(qMax(at.bottom(), one.bottom()));
        }
    return at;
}

void SubtitleLayer::redraw() {
    m_images.clear();
    for (int i = 0; i < m_picture->blocks(); ++i) m_images << m_picture->draw(i, m_lit, m_litColor);
    m_redrawn = true;
    update();
}

QSGNode *SubtitleLayer::updatePaintNode(QSGNode *old, UpdatePaintNodeData *) {
    QSGNode *root = old ? old : new QSGNode;
    if (std::exchange(m_redrawn, false) || !old) {
        while (QSGNode *child = root->firstChild()) {
            root->removeChildNode(child);
            delete child;
        }
        for (const QImage &image : std::as_const(m_images)) {
            QSGImageNode *node = window()->createImageNode();
            node->setTexture(window()->createTextureFromImage(image, QQuickWindow::TextureHasAlphaChannel));
            node->setOwnsTexture(true);
            node->setFiltering(QSGTexture::Linear);
            root->appendChildNode(node);
        }
    }
    if (m_picture)
        for (int i = 0; i < qMin(root->childCount(), m_picture->blocks()); ++i)
            static_cast<QSGImageNode *>(root->childAtIndex(i))->setRect(m_picture->place(i, m_cover));
    return root;
}

QList<QRectF> SubtitleLayer::places() const {
    QList<QRectF> all;
    for (int i = 0; m_picture && i < m_picture->blocks(); ++i) all << m_picture->place(i, m_cover);
    return all;
}

void SubtitleLayer::geometryChange(const QRectF &now, const QRectF &before) {
    QQuickItem::geometryChange(now, before);
    // a sample's height follows from its picture
    if (now.width() == before.width() && (now.height() == before.height() || !m_sample.isEmpty())) return;
    m_picture.reset();
    polish();
}

void SubtitleLayer::itemChange(ItemChange change, const ItemChangeData &value) {
    QQuickItem::itemChange(change, value);
    if (change != ItemDevicePixelRatioHasChanged && change != ItemSceneChange) return;
    m_picture.reset();
    polish();
}

bool SubtitleLayer::contains(const QPointF &point) const {
    return m_awake && m_picture && m_subtitles && m_picture->wordAt(point, m_cover).has_value();
}

void SubtitleLayer::light(const SubtitleWord &hovered) {
    m_hovered = hovered;
    const SubtitleWord word = hovered.block >= 0 ? hovered : askedWord().value_or(SubtitleWord{});
    emit askedChanged();
    if (word == m_lit) return;
    m_lit = word;
    if (m_picture) redraw();
}

void SubtitleLayer::hoverMoveEvent(QHoverEvent *event) {
    if (event->position() != event->oldPosF()) emit moved();
    if (m_picture) light(m_picture->wordAt(event->position(), m_cover).value_or(SubtitleWord{}));
}

void SubtitleLayer::hoverLeaveEvent(QHoverEvent *) { light({}); }

void SubtitleLayer::mousePressEvent(QMouseEvent *event) {
    m_pressed = contains(event->position());
    event->setAccepted(m_pressed);
}

// the first click has opened the word
void SubtitleLayer::mouseDoubleClickEvent(QMouseEvent *) { m_pressed = false; }

void SubtitleLayer::mouseReleaseEvent(QMouseEvent *event) {
    const auto word = m_picture && std::exchange(m_pressed, false) ? m_picture->wordAt(event->position(), m_cover) : std::nullopt;
    if (word) emit picked(m_picture->textOf(*word), word->at, m_picture->slotOf(*word));
}
