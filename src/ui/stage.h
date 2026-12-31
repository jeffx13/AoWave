#pragma once
#include <QQuickRhiItem>
#include <QVariantMap>
#include <memory>
#include <qqmlintegration.h>

struct StageAsset;

class Stage : public QQuickRhiItem
{
    Q_OBJECT
    QML_ELEMENT
    // under resources/themes, a picture's name with a slash brings its own
    Q_PROPERTY(QString folder READ folder WRITE setFolder NOTIFY folderChanged FINAL)
    Q_PROPERTY(bool running READ running WRITE setRunning NOTIFY runningChanged FINAL)
    Q_PROPERTY(int fps READ fps WRITE setFps NOTIFY fpsChanged FINAL)
    Q_PROPERTY(double still READ still WRITE setStill NOTIFY stillChanged FINAL)
    Q_PROPERTY(bool ready READ ready NOTIFY readyChanged FINAL)
    // the moment shown, in seconds of a clock all stages share, which stands while none runs
    Q_PROPERTY(double time READ time NOTIFY timeChanged FINAL)
public:
    explicit Stage(QQuickItem *parent = nullptr);
    ~Stage() override;

    QString folder() const { return m_folder; }
    void setFolder(const QString &folder);
    bool running() const { return m_running; }
    void setRunning(bool running);
    int fps() const { return m_fps; }
    void setFps(int fps);
    double still() const { return m_still; }
    void setStill(double still);
    bool ready() const { return m_ready; }
    double time() const { return m_time; }

    // only while paint runs, a look has stage.glsl's names (or in u) and pic, flow, shader, x, y, w, h
    Q_INVOKABLE void plate(const QVariantMap &look);
    // x y lower left, s width, sy stretch, q 0 to 1 through the poses, turn mirrors
    Q_INVOKABLE void puppet(const QVariantMap &look);
    // each [x, y, size, angle, kind, opacity]; kind 0 is a drop, above .1 a leaf, above .5 a petal
    Q_INVOKABLE void dots(const QVariantList &dots, const QVariantMap &look = {});

    Q_INVOKABLE QSizeF pictureSize(const QString &name) const;
    Q_INVOKABLE void repaint();

signals:
    void paint(double t);
    void folderChanged();
    void runningChanged();
    void fpsChanged();
    void stillChanged();
    void readyChanged();
    void timeChanged();

protected:
    QQuickRhiItemRenderer *createRenderer() override;
    void updatePolish() override;
    void geometryChange(const QRectF &now, const QRectF &before) override;
    void itemChange(ItemChange change, const ItemChangeData &data) override;

private:
    struct Layer;
    struct Painting;
    class Renderer;
    class Room;

    QString pathOf(const QString &name) const;
    void dress(Layer &layer, const QVariantMap &look, const QString &picture);
    void clockChanged();
    void forget();

    QString m_folder;
    bool m_running = false, m_ran = false, m_ready = false, m_dirty = false;
    int m_fps = 30, m_unseen = 0;
    double m_still = 0, m_time = 0, m_due = 0;
    // set only while paint runs
    std::unique_ptr<Painting> m_next;
    std::shared_ptr<const Painting> m_shown;
};
