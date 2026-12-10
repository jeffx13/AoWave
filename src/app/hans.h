#pragma once
#include <QString>

namespace Hans {

// the two faces of AoWave.ttc, made by dev/tools/font.py
inline constexpr char kFamily[] = "AoWave Round", kSimplifiedFamily[] = "AoWave Simplified";

QString family(bool simplify);

// Traditional characters as their Simplified forms
QString fold(const QString &text);

bool simplifying();

}
