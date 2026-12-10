#pragma once
#include <QByteArray>
#include <QString>

// The bundled font has no Traditional Chinese of its own, so the app shows those characters in their
// Simplified forms; search compares both scripts through the same table.
namespace Hans {

// fills the table from the font's characters; with simplify, and where it can, returns the font
// drawing each Traditional character it lacks with its Simplified form's glyph, else the font as is
QByteArray adopt(const QByteArray &font, bool simplify);

// the table's Traditional characters as their Simplified forms
QString fold(const QString &text);

// the font adopted at start draws Traditional characters as Simplified ones
bool patched();

// patched() and that font is the app's
bool simplifying();

}
