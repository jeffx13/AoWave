#pragma once
#include <QAbstractAnimation>
#include <QMatrix4x4>
#include <QObject>
#include <array>
#include <qqmlintegration.h>

class Water : public QObject {
    Q_OBJECT
    QML_ELEMENT
    // sixteen heights from left to right, four a row, 0 at rest
    Q_PROPERTY(QMatrix4x4 heights READ heights NOTIFY moved FINAL)
    Q_PROPERTY(bool awake READ awake NOTIFY awakeChanged FINAL)
public:
    explicit Water(QObject *parent = nullptr);

    QMatrix4x4 heights() const;
    bool awake() const { return m_clock.state() == QAbstractAnimation::Running; }

    // at is 0 to 1 across; push is down, or up when negative
    Q_INVOKABLE void stir(double at, double push);
    // all of it to the right, or to the left below zero
    Q_INVOKABLE void tilt(double push);

    static constexpr int kPoints = 16;
    void step(double seconds);

signals:
    void moved();
    void awakeChanged();

private:
    class Clock final : public QAbstractAnimation {
    public:
        explicit Clock(Water *water) : m_water(water) {}
        int duration() const override { return -1; }
        void wake() { m_last = 0; start(); }
    protected:
        void updateCurrentTime(int ms) override;
    private:
        Water *m_water;
        int m_last = 0;
    };

    void wake();

    std::array<double, kPoints> m_height{}, m_speed{};
    Clock m_clock{this};
};
