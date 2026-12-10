#pragma once
#include <QByteArray>
#include <QElapsedTimer>
#include <QList>
#include <QObject>
#include <QSize>
#include <QString>
#include <QTimer>
#include <QVariantList>
#include <QVariantMap>
#include <algorithm>
#include <cstdint>
#include <functional>
#include <memory>
#include <optional>
#include <vector>
#include <QDateTime>
#include <QHash>
#include <QJsonObject>
#include <initializer_list>
#include <span>

struct VideoFacts;

class UpscalerHost {
public:
    virtual ~UpscalerHost() = default;

    virtual void commandAsync(const QList<QByteArray> &args) = 0;
    // reading vo-passes stalls mpv until the frame is drawn, so ask seldom
    virtual void askPasses(std::function<void(const QByteArray &json)> answer) = 0;
    virtual std::optional<int64_t> intProperty(const char *name) const = 0;
    virtual std::optional<double> doubleProperty(const char *name) const = 0;
    virtual QByteArray stringProperty(const char *name) const = 0;

    virtual QSize displaySize() const = 0;
    virtual QSize screenSize() const = 0;
    virtual bool steady() const = 0;
    // nobody sees the picture or it is shown as it comes, so nothing is upscaled
    virtual bool resting() const = 0;
    // before a first file no video property exists, and a read waits on mpv's window
    virtual bool anyFileLoaded() const = 0;
    virtual void upscalerNote(const QString &text) = 0;
    // fills in how the picture sits in the window, if not simply all of it
    virtual void placed(VideoFacts &video) const { Q_UNUSED(video); }
};

struct VideoFacts {
    QSize source;
    double fps = 0;
    double speed = 1;
    QSize display;
    QSize screen;
    // over the whole window, a quarter turned, and larger than it fits
    bool fills = false, turned = false;
    double zoom = 1;

    double scale() const {
        if (source.isEmpty() || display.isEmpty()) return 0;
        const QSize upright = turned ? source.transposed() : source;
        const double across = display.width() / double(upright.width()), down = display.height() / double(upright.height());
        return (fills ? std::max(across, down) : std::min(across, down)) * zoom;
    }
};

struct UpscalerState {
    QString text;
    bool working = false;

    bool operator==(const UpscalerState &) const = default;
};

struct UpscalerPlan {
    QString shaders;
    QByteArray filter;

    bool operator==(const UpscalerPlan &) const = default;
};

class UpscalerCosts;

class UpscalerBackend : public QObject {
    Q_OBJECT
public:
    using QObject::QObject;

    virtual QString id() const = 0;
    virtual QString name() const = 0;
    virtual bool offered() const = 0;
    virtual QString stepName() const { return {}; }
    virtual QString stepLabel() const { return {}; }
    virtual QString status(const VideoFacts &video) const { Q_UNUSED(video); return {}; }
    virtual UpscalerState state(const VideoFacts &video) const;
    virtual QVariantMap describe() const { return {{QStringLiteral("id"), id()}, {QStringLiteral("name"), name()}}; }
    virtual UpscalerPlan plan(const VideoFacts &video, const UpscalerPlan &current) = 0;
    virtual QString notice(const VideoFacts &video) const;
    virtual void applied(const UpscalerPlan &now) { Q_UNUSED(now); }
    virtual void picked(const VideoFacts &video) { Q_UNUSED(video); }
    virtual void unpicked() {}
    virtual void fileStarted() {}
    virtual void restartWatch() {}
    virtual void useCosts(UpscalerCosts *costs) { Q_UNUSED(costs); }

signals:
    void replan();
    void note(const QString &text);
};

struct LoadSample {
    double fresh = 0;
    double freshPeak = 0;
    double redraw = 0;
    double fpsEff = 24;
    double utilization = 0;
    bool settled = false;
};
Q_DECLARE_METATYPE(LoadSample)

// overloaded after 3 ticks over 90%, or from a third load, 3 lossy of 4 or 4 ticks 0.2 s late
class LoadWatch : public QObject {
    Q_OBJECT
public:
    LoadWatch(UpscalerHost &host, std::function<bool()> counts, QObject *parent = nullptr);

    static constexpr int kTickMs = 500;
    static constexpr int kSettleTicks = 4;
    static constexpr int kRoomTicks = 120;
    static constexpr int kAskTicks = 20;
    static constexpr double kHot = 0.90;
    static constexpr double kWorthLighter = 0.33;

    void start() { m_timer.start(); }
    void stop() {
        m_timer.stop();
        ++m_run;
    }
    void restart();
    void tick();
    int age() const { return m_age; }
    void resetAge() { m_age = 0; }
    double utilization() const { return m_last.utilization; }
    const LoadSample &last() const { return m_last; }

    // vo-passes JSON in ns, the result in ms
    static void passTimes(const QByteArray &json, double &fresh, double &freshPeak, double &redraw);

signals:
    void overloaded();
    void roomToGrow();
    void sampled(const LoadSample &sample);

private:
    LoadSample sampleOf(const QByteArray &passes, double speed) const;
    void judge();

    UpscalerHost &m_host;
    std::function<bool()> m_counts;
    QTimer m_timer;
    bool m_started = false;
    bool m_asking = false;
    int m_askIn = 0;
    int m_run = 0;
    int m_settle = kSettleTicks;
    int m_age = 0;
    int64_t m_drops = 0, m_delayed = 0, m_mistimed = 0, m_counters = 0;
    int m_added[4] = {0, 0, 0, 0};
    int m_hot = 0, m_late = 0, m_room = 0;
    LoadSample m_last;
};

class UpscalerCosts : public QObject {
    Q_OBJECT
public:
    static constexpr int kMaxEntries = 500;
    static constexpr double kBlend = 0.3;

    UpscalerCosts(const QString &path, const QByteArray &adapter, QObject *parent = nullptr);
    ~UpscalerCosts() override { save(); }

    void record(const QString &id, const QString &step, QSize source, QSize screen, double ms);
    // measuredNow leaves out earlier runs of the app, when a game may have shared the card
    std::optional<double> predict(const QString &id, const QString &step, QSize source, QSize screen, bool measuredNow = false) const;
    int size() const { return int(m_entries.size()); }
    bool save();

private:
    struct Entry {
        double ms = 0;
        quint64 used = 0;
        bool now = false;
    };
    void load();
    void changed();
    static QString keyOf(const QString &id, const QString &step, QSize source, QSize screen);

    QString m_path;
    QString m_adapter;
    QHash<QString, Entry> m_entries;
    QJsonObject m_others;
    quint64 m_clock = 0;
    bool m_dirty = false;
    QTimer m_saveLater;
};

class SteppedBackend : public UpscalerBackend {
    Q_OBJECT
public:
    SteppedBackend(UpscalerHost &host, std::function<bool()> counts, QObject *parent = nullptr);

    void picked(const VideoFacts &video) override;
    void fileStarted() override;
    void restartWatch() override { m_watch.restart(); }
    void useCosts(UpscalerCosts *costs) override { m_costs = costs; }
    QString status(const VideoFacts &video) const override;

    LoadWatch &watch() { return m_watch; }
    void stepDownForTest() { stepDown(); }
    static double headroom();
    static void forceBattery(std::optional<bool> on);

    static constexpr double kUpLimit = 0.70;
    static constexpr int kUndoTicks = 40;
    // a game or a build that shared the GPU is over by then
    static inline int forgetAfterMs = 60 * 60 * 1000;

protected:
    struct Remembered {
        int step = 0;
        bool hard = false;
        QElapsedTimer since;
    };

    virtual QList<int> rungs(const VideoFacts &video) const = 0;
    virtual QString kindOf(const VideoFacts &video) const = 0;
    virtual double predicted(int, const VideoFacts &, bool = false) const { return -1; }
    virtual double scaledUp(int from, int to, double utilization) const { Q_UNUSED(from); Q_UNUSED(to); Q_UNUSED(utilization); return -1; }
    int initial(const QList<int> &rungs, const VideoFacts &video) const;
    enum class Move { Down, Up, Undone };
    virtual void moved(int from, int to, Move why, const VideoFacts &video) = 0;
    virtual void onLoad(const LoadSample &) {}

    int levelFor(const VideoFacts &video) const;
    int choose(const VideoFacts &video);
    VideoFacts playing() const;
    const Remembered *recall(const QString &kind) const;
    void remember(const QString &kind, Remembered what);

    UpscalerHost &m_host;
    LoadWatch m_watch;
    QHash<QString, Remembered> m_remembered;
    UpscalerCosts *m_costs = nullptr;

private:
    void stepDown();
    void stepUp();
    void onSampled(const LoadSample &sample);

    static constexpr int kNone = -1;
    int m_cap = kNone;
    int m_planned = kNone;
    QString m_plannedFor;
    bool m_up = false;
    int m_upAt = 0;
    // drops from each step in this file, since a heavy scene that comes back must not cycle
    QHash<int, int> m_dropsHere;
};

class Upscaler : public QObject {
    Q_OBJECT
public:
    explicit Upscaler(UpscalerHost &host);
    ~Upscaler() override { closeLoadRun(); }

    void init(const QByteArray &adapter);
    void saveCosts() { if (m_costs) m_costs->save(); }
    QVariantList upscalers() const;
    void apply();
    void pick(const QString &id);
    void onPictureChanged();
    void onStartFile();
    void onResized();
    void onScreenChanged() { m_refresh.start(); }
    void onSpeedChanged();
    void restartWatch();
    QString status() const { return m_status; }
    const UpscalerState &state() const { return m_state; }

signals:
    void upscalersChanged();
    void statusChanged();

private:
    UpscalerBackend *backend(const QString &id) const;
    void refreshOffers();
    void setShaders(const QString &shaders, const QString &id);
    void setFilter(const QByteArray &filter, const QString &id);
    void logLoad();
    void closeLoadRun();
    void refreshStatus();
    void report(const QString &status, const UpscalerState &state);

    UpscalerHost &m_host;
    std::vector<UpscalerBackend *> m_backends;
    UpscalerCosts *m_costs = nullptr;
    QList<bool> m_offered;
    QTimer m_refresh;
    QTimer m_load;
    QTimer m_statusTimer;
    QString m_status;
    QString m_statusSubject;
    UpscalerState m_state;
    int64_t m_loadDrops = 0, m_loadDelayed = 0, m_loadMistimed = 0;
    // a run is one video at one step and size
    struct LoadRun {
        QString subject;
        int samples = 0;
        double fresh = 0, peak = 0;
        int64_t drops = 0, delayed = 0, mistimed = 0;
    } m_run;
    QString m_id;
    UpscalerPlan m_current;
};

struct ShaderChain {
    const char *id;
    const char *name;
    std::initializer_list<const char *> files;
    std::initializer_list<const char *> lighter;
    std::initializer_list<const char *> clean;
};

namespace ShaderChains {
std::span<const ShaderChain> all();

// upstream gates start at 1.2x (Anime4K) or 1.3x (ArtCNN), these at 0.99x; empty if nothing changes
QString patched(const QString &glsl);

QString list(std::initializer_list<const char *> files, const QString &configDir);
QStringList lists(const QString &configDir);
}

class ShaderBackend : public SteppedBackend {
    Q_OBJECT
public:
    ShaderBackend(UpscalerHost &host, const ShaderChain &chain, QObject *parent = nullptr);

    QString id() const override { return QLatin1String(m_chain.id); }
    QString name() const override { return QLatin1String(m_chain.name); }
    bool offered() const override;
    QString stepName() const override;
    QString stepLabel() const override;
    UpscalerState state(const VideoFacts &video) const override;
    UpscalerPlan plan(const VideoFacts &video, const UpscalerPlan &current) override;
    QString notice(const VideoFacts &video) const override;
    void applied(const UpscalerPlan &now) override;
    // two chains can share a step's files, so the one left must let go of them
    void unpicked() override { m_shaders.clear(); }

protected:
    QList<int> rungs(const VideoFacts &video) const override;
    QString kindOf(const VideoFacts &video) const override;
    double predicted(int step, const VideoFacts &video, bool measuredNow = false) const override;
    double scaledUp(int from, int to, double utilization) const override;
    void moved(int from, int to, Move why, const VideoFacts &video) override;
    void onLoad(const LoadSample &sample) override;

private:
    struct Step {
        int weight;
        std::initializer_list<const char *> files;
        const char *name;
    };
    QList<Step> steps() const;
    bool all(std::initializer_list<const char *> files) const;
    QString noticeFor(int level) const;
    bool cleansUpOnly(const VideoFacts &video) const;

    const ShaderChain &m_chain;
    QString m_shaders;
    int m_level = 0;
};

class VsrBackend : public UpscalerBackend {
    Q_OBJECT
public:
    explicit VsrBackend(const QByteArray &mode, QObject *parent = nullptr);

    static double scale(double fit, int64_t w, int64_t h);

    QString id() const override { return QStringLiteral("vsr"); }
    QString name() const override;
    bool offered() const override { return !m_mode.isEmpty(); }
    QVariantMap describe() const override;
    UpscalerPlan plan(const VideoFacts &video, const UpscalerPlan &current) override;

private:
    QByteArray m_mode;
};
