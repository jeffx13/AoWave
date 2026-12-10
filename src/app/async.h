#pragma once
#include <QElapsedTimer>
#include <QFuture>
#include <QList>
#include <QtGlobal>
#include <atomic>
#include <memory>
#include <QVarLengthArray>

template <typename Waitable>
void waitFor(Waitable &waitable, const char *what) {
    if (!waitable.isRunning()) return;
    QElapsedTimer waited;
    waited.start();
    try {
        waitable.waitForFinished();
    } catch (...) {
        qWarning("%s threw during shutdown", what);
    }
    if (waited.elapsed() > 200) qInfo("waited %lld ms for %s", waited.elapsed(), what);
}

// cancel the tokens, then wait here before destroying what runs touch
class RunSet {
public:
    template <typename T>
    QFuture<T> add(QFuture<T> run) {
        m_runs.removeIf([](const QFuture<void> &f) { return f.isFinished(); });
        m_runs.append(run);
        return run;
    }

    void waitAll(const char *what) {
        for (QFuture<void> &run : m_runs) waitFor(run, what);
        m_runs.clear();
    }

    bool finished() const {
        for (const QFuture<void> &run : m_runs)
            if (!run.isFinished()) return false;
        return true;
    }

private:
    QList<QFuture<void>> m_runs;
};

class CancelToken {
public:
    CancelToken() : m_flag(std::make_shared<std::atomic<bool>>(false)) {}

    void cancel() const { m_flag->store(true, std::memory_order_relaxed); }

    bool isCancelled() const {
        if (m_flag->load(std::memory_order_relaxed)) return true;
        for (const auto &flag : m_extra)
            if (flag->load(std::memory_order_relaxed)) return true;
        return false;
    }

    CancelToken composeWith(const CancelToken &other) const {
        CancelToken c = *this;
        c.m_extra.append(other.m_flag);
        for (const Flag &flag : other.m_extra) c.m_extra.append(flag);
        return c;
    }

private:
    using Flag = std::shared_ptr<std::atomic<bool>>;
    Flag                     m_flag;
    QVarLengthArray<Flag, 2> m_extra;
};
