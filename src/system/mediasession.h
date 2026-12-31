#pragma once
#include <QObject>
#include <memory>

class QByteArray;
class QWindow;

namespace Voice {
// volume is from 0 to 100
void play(const QByteArray &recording, double volume);
// false where Windows has no voice for the language
bool say(const QString &words, const QString &language, double volume);
}

class MediaSession : public QObject {
    Q_OBJECT
public:
    explicit MediaSession(QWindow *window);
    ~MediaSession() override;

    void setTrack(const QString &title, const QString &subtitle = {});
    void setPlaying(bool playing);
    void setProgress(double position, double duration);

signals:
    void previousRequested();
    void playPauseRequested();
    void nextRequested();
    // the PC goes to sleep as soon as this returns
    void suspending();
    // told once at the start as well
    void screenSwitched(bool on);

private:
    struct Native;
    std::unique_ptr<Native> m_native;
};
