#pragma once
#include "media/player/subtitles.h"
#include <QColor>
#include <QImage>
#include <QQuickItem>
#include <array>
#include <memory>
#include <optional>

class QTextLayout;

struct SubtitleFrame {
    struct Line {
        QList<Cue> cues;
        QString    lang;
        QColor     color;
        // relative to the size in Settings
        double     scale = 1;
        // in 720ths of the picture's height, as every length here
        double     outline = 0, shadow = 0;
    };
    std::array<Line, 2> lines;
    QString font;
    bool    bold = false;
    double  size = 40;
    int     pos = 100;
    // how black the box behind the words is, in percent
    int     box = 0;
    // each keeps its place while the other is silent
    bool    two = false;
    // the second line cannot be read
    bool    veiled = false;
    bool    raised = false;
    // how much of the height and of the width the picture fills, in the middle
    double  filled = 1, across = 1;
    // from the top down, wherever Settings puts them
    bool    stacked = false;

    // the look alone, from Settings
    static SubtitleFrame plain();
    static SubtitleFrame of(const Subtitles &subtitles);
};

// where a word stands in a picture
struct SubtitleWord {
    int block = -1, paragraph = 0, from = 0, length = 0;
    // the character of it that was pointed at
    int at = 0;
    bool operator==(const SubtitleWord &other) const {
        return block == other.block && paragraph == other.paragraph && from == other.from && length == other.length;
    }
};

// a control bar lift units high, and a panel from top (0 for none) to bottom and left to right
struct SubtitleCover { double lift = 0, top = 0, bottom = 0, left = 0, right = 0; };

class SubtitlePicture {
public:
    // unit is a 720th of the picture's height, or what the size is reckoned from instead
    SubtitlePicture(const SubtitleFrame &frame, QSizeF size, double unit, double scale);
    ~SubtitlePicture();

    int blocks() const { return int(m_blocks.size()); }
    // clear of the cover, smaller where that leaves little room and empty where it leaves none
    QRectF place(int block, const SubtitleCover &cover = {}) const;
    QImage draw(int block, const SubtitleWord &lit = {}, const QColor &color = {}) const;
    double height() const;
    // height of two rows of each at the foot; 0 where Position puts them well above
    double foot() const;
    // the word at a point of the picture, never a veiled one
    std::optional<SubtitleWord> wordAt(QPointF point, const SubtitleCover &cover = {}) const;
    std::optional<SubtitleWord> find(int slot, const QString &text, int from, int length) const;
    QRectF rectOf(const SubtitleWord &word, const SubtitleCover &cover = {}) const;
    QString textOf(const SubtitleWord &word) const;
    int slotOf(const SubtitleWord &word) const { return m_blocks[word.block].slot; }

    static void paintOn(QImage &picture, const SubtitleFrame &frame);

private:
    struct Paragraph {
        std::shared_ptr<QTextLayout> layout;
        QString text;
    };
    // the lines of one subtitle that stand together at the bottom, or at the top
    struct Block {
        int    slot = 0;
        bool   top = false;
        double em = 0;
        int    rows = 0;
        double width = 0;
        QList<Paragraph> paragraphs;
    };
    SubtitleFrame m_frame;
    QSizeF m_size;
    double m_unit, m_scale;
    QList<Block> m_blocks;
    double margin(const Block &block) const;
    double letter() const;
    int rowsOf(int slot, bool top) const;
};

class SubtitleLayer : public QQuickItem {
    Q_OBJECT
    QML_ELEMENT
    Q_PROPERTY(Subtitles *subtitles MEMBER m_subtitles WRITE setSubtitles NOTIFY subtitlesChanged)
    // two lines shown instead of the video's, to preview the style
    Q_PROPERTY(QStringList sample MEMBER m_sample NOTIFY contentChanged)
    Q_PROPERTY(double sampleUnit MEMBER m_sampleUnit NOTIFY contentChanged)
    Q_PROPERTY(bool firstOnly MEMBER m_firstOnly NOTIFY contentChanged)
    // how much of the bottom the control bar covers
    Q_PROPERTY(double lift READ lift WRITE setLift NOTIFY liftChanged)
    // an open panel, 0 for none; lines it would cover move below, beside or above, or hide
    Q_PROPERTY(double panelTop READ panelTop WRITE setPanelTop NOTIFY liftChanged)
    Q_PROPERTY(double panelBottom READ panelBottom WRITE setPanelBottom NOTIFY liftChanged)
    Q_PROPERTY(double panelLeft READ panelLeft WRITE setPanelLeft NOTIFY liftChanged)
    Q_PROPERTY(double panelRight READ panelRight WRITE setPanelRight NOTIFY liftChanged)
    // the video's, 0 while it is not known or where the picture covers the player
    Q_PROPERTY(double pictureAspect MEMBER m_pictureAspect NOTIFY contentChanged)
    Q_PROPERTY(double pictureZoom   MEMBER m_pictureZoom   NOTIFY contentChanged)
    // whether the pointer finds words
    Q_PROPERTY(bool awake MEMBER m_awake NOTIFY awakeChanged)
    Q_PROPERTY(QColor litColor MEMBER m_litColor NOTIFY contentChanged)
    // how high the usual lines stand at the foot, which stays as they come and go
    Q_PROPERTY(double rows READ rows NOTIFY rowsChanged)
    // the word whose card is open, spanning it across and all lines there in height
    Q_PROPERTY(QRectF asked READ asked NOTIFY askedChanged)
public:
    explicit SubtitleLayer(QQuickItem *parent = nullptr);
    ~SubtitleLayer() override;
    void setSubtitles(Subtitles *subtitles);

    double lift() const { return m_cover.lift; }
    double panelTop() const { return m_cover.top; }
    double panelBottom() const { return m_cover.bottom; }
    double panelLeft() const { return m_cover.left; }
    double panelRight() const { return m_cover.right; }
    void setLift(double lift) { setCover(m_cover.lift, lift); }
    void setPanelTop(double top) { setCover(m_cover.top, top); }
    void setPanelBottom(double bottom) { setCover(m_cover.bottom, bottom); }
    void setPanelLeft(double left) { setCover(m_cover.left, left); }
    void setPanelRight(double right) { setCover(m_cover.right, right); }

    bool contains(const QPointF &point) const override;

    QRectF asked() const;
    double rows() const { return m_rows; }

    // for tests, what is drawn in item units
    QList<QRectF> places() const;

signals:
    void subtitlesChanged();
    void contentChanged();
    void liftChanged();
    void awakeChanged();
    void askedChanged();
    void rowsChanged();
    // the pointer moved on a word, which nothing below it hears of
    void moved();
    void picked(const QString &text, int at, int slot);

protected:
    void updatePolish() override;
    QSGNode *updatePaintNode(QSGNode *old, UpdatePaintNodeData *) override;
    void geometryChange(const QRectF &now, const QRectF &before) override;
    void itemChange(ItemChange change, const ItemChangeData &value) override;
    void hoverEnterEvent(QHoverEvent *event) override { hoverMoveEvent(event); }
    void hoverMoveEvent(QHoverEvent *event) override;
    void hoverLeaveEvent(QHoverEvent *event) override;
    void mousePressEvent(QMouseEvent *event) override;
    void mouseReleaseEvent(QMouseEvent *event) override;
    void mouseDoubleClickEvent(QMouseEvent *event) override;

private:
    Subtitles *m_subtitles = nullptr;
    QStringList m_sample;
    double m_sampleUnit = 0;
    bool m_firstOnly = false, m_awake = false;
    double m_pictureAspect = 0, m_pictureZoom = 1;
    SubtitleCover m_cover;
    double m_rows = 0;
    void setCover(double &part, double value) { if (std::exchange(part, value) != value) emit liftChanged(); }
    QColor m_litColor;
    std::unique_ptr<SubtitlePicture> m_picture;
    SubtitleWord m_lit, m_hovered;
    QList<QImage> m_images;
    bool m_redrawn = false, m_pressed = false;
    std::optional<SubtitleWord> askedWord() const;
    // the word under the pointer, else the one whose card is open
    void light(const SubtitleWord &hovered);
    void redraw();
};
