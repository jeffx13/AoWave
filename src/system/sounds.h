#pragma once
#include <QObject>
#include <QTimer>
#include <memory>
#include <qqmlintegration.h>

class Sounds : public QObject {
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON
    Q_PROPERTY(bool hushed MEMBER m_hushed NOTIFY hushedChanged FINAL)
public:
    explicit Sounds(QObject *parent = nullptr);
    ~Sounds() override;

    // pitch 2 is an octave up, gain is from 0 to 1
    Q_INVOKABLE void play(const QString &name, double pitch = 1, double gain = 1);

signals:
    void hushedChanged();

private:
    struct Mixer;
    std::unique_ptr<Mixer> m_mixer;
    QTimer m_rest;
    bool m_hushed = false;
};
