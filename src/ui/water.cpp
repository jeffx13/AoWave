#include "ui/water.h"
#include <algorithm>
#include <cmath>
#include <numeric>

Water::Water(QObject *parent) : QObject(parent) {
    connect(&m_clock, &QAbstractAnimation::stateChanged, this, &Water::awakeChanged);
}

QMatrix4x4 Water::heights() const {
    float values[kPoints];
    std::ranges::copy(m_height, values);
    return QMatrix4x4(values);
}

void Water::wake() {
    if (!awake()) m_clock.wake();
}

void Water::stir(double at, double push) {
    std::array<double, kPoints> speed;
    for (int i = 0; i < kPoints; ++i) {
        const double far = (i / double(kPoints - 1) - at) * 7;
        speed[i] = -push * std::exp(-far * far);
    }
    // what goes down in one place comes up in the others
    const double mean = std::reduce(speed.begin(), speed.end()) / kPoints;
    for (int i = 0; i < kPoints; ++i) m_speed[i] += (speed[i] - mean) * 9;
    wake();
}

void Water::tilt(double push) {
    for (int i = 0; i < kPoints; ++i) m_speed[i] += push * (i / double(kPoints - 1) * 2 - 1) * 5;
    wake();
}

void Water::step(double seconds) {
    constexpr double part = 0.004, pull = 1100, weight = 9, loss = 2.1;
    for (double left = std::min(seconds, 0.05); left > 0; left -= part) {
        std::array<double, kPoints> push;
        for (int i = 0; i < kPoints; ++i) {
            const double before = m_height[std::max(i - 1, 0)], after = m_height[std::min(i + 1, kPoints - 1)];
            push[i] = pull * (before + after - 2 * m_height[i]) - weight * m_height[i] - loss * m_speed[i];
        }
        for (int i = 0; i < kPoints; ++i) {
            m_speed[i] += push[i] * part;
            m_height[i] = std::clamp(m_height[i] + m_speed[i] * part, -1.0, 1.0);
        }
    }
    const auto still = [](double value, double least) { return std::abs(value) < least; };
    if (std::ranges::all_of(m_height, [&](double h) { return still(h, 0.004); }) && std::ranges::all_of(m_speed, [&](double v) { return still(v, 0.05); })) {
        m_height.fill(0);
        m_speed.fill(0);
        m_clock.stop();
    }
    emit moved();
}

void Water::Clock::updateCurrentTime(int ms) {
    const int passed = ms - m_last;
    m_last = ms;
    if (passed > 0) m_water->step(passed / 1000.0);
}
