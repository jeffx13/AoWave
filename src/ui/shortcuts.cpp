#include "ui/shortcuts.h"

#include <QKeySequence>
#include <QSet>
#include <algorithm>
#include "app/settings.h"

namespace {

const QString kGroup = QStringLiteral("shortcuts/");
Shortcuts *s_current = nullptr;

QString normalized(const QString &text) {
    return QKeySequence::fromString(text, QKeySequence::PortableText).toString(QKeySequence::PortableText);
}

// the player's and Explore's keys never meet, so they may share one; the app's work everywhere
bool clash(QLatin1String a, QLatin1String b) {
    return a == b || a == QLatin1String("app") || b == QLatin1String("app");
}

}

Shortcuts::Shortcuts(QObject *parent) : QObject(parent) {
    // in the order Settings lists them, related actions together
    m_actions = {
        {"playPause", "player", {"Space", "Clear"}},
        {"seekBack", "player", {"Left", "Z"}},
        {"seekForward", "player", {"Right", "X"}},
        {"skipBack", "player", {"End", "Ctrl+Z"}},
        {"skipForward", "player", {"PgDown", "Ctrl+X"}},
        {"frameStep", "player", {"."}},
        {"frameBackStep", "player", {","}},
        // no key: S is Slower, beside D for Faster
        {"skipSegment", "player", {}},
        {"abLoop", "player", {"L"}},
        {"previousEpisode", "player", {"Home", "Ctrl+S"}},
        {"nextEpisode", "player", {"PgUp", "Ctrl+D"}},
        {"previousPlaylist", "player", {"Ctrl+Shift+S"}},
        {"nextPlaylist", "player", {"Ctrl+Shift+D"}},
        {"previousChapter", "player", {"Ctrl+Left"}},
        {"nextChapter", "player", {"Ctrl+Right"}},
        {"volumeUp", "player", {"Up", "Q"}},
        {"volumeDown", "player", {"Down", "A"}},
        {"mute", "player", {"M"}},
        {"faster", "player", {"+", "D"}},
        {"slower", "player", {"-", "S"}},
        {"doubleSpeed", "player", {"R"}},
        {"subtitles", "player", {"C"}},
        {"danmaku", "player", {"V"}},
        {"subtitlesEarlier", "player", {"Ctrl+["}},
        {"subtitlesLater", "player", {"Ctrl+]"}},
        {"audioEarlier", "player", {"Ctrl+-"}},
        {"audioLater", "player", {"Ctrl+=", "Ctrl++"}},
        {"deband", "player", {"B"}},
        {"debandFull", "player", {"Ctrl+B"}},
        {"upscalerAnime4k", "player", {"Ctrl+1"}},
        {"upscalerAnimeJaNai", "player", {"Ctrl+2"}},
        {"upscalerVsr", "player", {"Ctrl+3"}},
        {"upscalerArtCnn", "player", {"Ctrl+4"}},
        {"upscalerArtCnnFast", "player", {"Ctrl+5"}},
        {"upscalerOff", "player", {"Ctrl+0"}},
        {"fullscreen", "player", {"F"}},
        {"pip", "player", {"Ctrl+A"}},
        {"leave", "player", {"Esc"}},
        {"panel", "player", {"G"}},
        {"playlist", "player", {"P", "W"}},
        {"title", "player", {"Tab", "*"}},
        {"peek", "player", {"/"}},
        {"screenshot", "player", {"F12"}},
        {"copyFrame", "player", {"Ctrl+F12"}},
        {"copyLink", "player", {"Ctrl+C"}},
        {"openFile", "player", {"E"}},
        {"openFolder", "player", {"Ctrl+E"}},
        {"openDownloads", "player", {"Ctrl+Shift+E"}},
        {"openClipboard", "player", {"Ctrl+V"}},
        {"sortLatest", "explore", {"L"}},
        {"sortPopular", "explore", {"P"}},
        {"sortRated", "explore", {"R"}},
        {"sortAdded", "explore", {"N"}},
        {"sortMenu", "explore", {"S"}},
        {"filters", "explore", {"F"}},
        {"resetFilters", "explore", {"X"}},
        {"back", "app", {"Alt+Left"}},
        {"forward", "app", {"Alt+Right"}},
        {"nextPage", "app", {"Ctrl+Tab"}},
        {"previousPage", "app", {"Ctrl+Shift+Tab"}},
        {"pageSearch", "app", {"1"}},
        {"pageInfo", "app", {"2"}},
        {"pageLibrary", "app", {"3"}},
        {"pagePlayer", "app", {"4"}},
        {"pageDownloads", "app", {"5"}},
        {"pageHistory", "app", {"6"}},
        {"pageLogs", "app", {"7"}},
        {"pageSettings", "app", {"8"}},
        {"quickSearch", "app", {"Ctrl+K"}},
        {"reload", "app", {"Ctrl+R"}},
        {"toggleWatched", "app", {"Del"}},
        {"bossKey", "app", {"Ctrl+Q"}},
        {"bossScreen", "app", {"Ctrl+Space"}},
        {"close", "app", {"Ctrl+W"}},
    };
    for (Action &action : m_actions)
        for (QString &key : action.defaults) key = normalized(key);
    load();
    s_current = this;
}

// saved keys as saved (an empty list is none); other actions get the defaults no saved key holds
void Shortcuts::load() {
    m_keys.clear();
    QHash<QString, QList<QLatin1String>> taken;  // a key's holders' groups
    const auto take = [&taken](const QString &key, QLatin1String group) {
        const QList<QLatin1String> holders = taken.value(key);
        if (std::any_of(holders.begin(), holders.end(), [group](QLatin1String held) { return clash(held, group); }))
            return false;
        taken[key] << group;
        return true;
    };
    for (const Action &action : std::as_const(m_actions)) {
        const QVariant saved = Settings::instance().value(kGroup + QLatin1String(action.id));
        if (!saved.isValid()) continue;
        // as key presses read, and a key saved by hand for two actions stays with the first
        QStringList keys;
        for (const QString &key : saved.toStringList())
            if (const QString read = normalized(key); !read.isEmpty() && take(read, QLatin1String(action.group))) keys << read;
        m_keys.insert(QLatin1String(action.id), keys);
    }
    for (const Action &action : std::as_const(m_actions)) {
        if (m_keys.contains(QLatin1String(action.id))) continue;
        QStringList keys;
        for (const QString &key : action.defaults)
            if (take(key, QLatin1String(action.group))) keys << key;
        m_keys.insert(QLatin1String(action.id), keys);
    }
}

Shortcuts::~Shortcuts() {
    if (s_current == this) s_current = nullptr;
}

QString Shortcuts::firstKey(const QString &action) {
    return s_current ? s_current->m_keys.value(action).value(0) : QString();
}

QString Shortcuts::keyText(int key, int modifiers) {
    Qt::KeyboardModifiers held = Qt::KeyboardModifiers(modifiers)
                                 & (Qt::ControlModifier | Qt::AltModifier | Qt::ShiftModifier | Qt::MetaModifier);
    if (key > 0x20 && key < 0x7f && !QChar(key).isLetterOrNumber()) held &= ~Qt::ShiftModifier;
    return QKeySequence(QKeyCombination(held, Qt::Key(key))).toString(QKeySequence::PortableText);
}

QString Shortcuts::actionFor(const QString &keyText, const QString &group) const {
    const QByteArray wanted = group.toLatin1();
    for (const Action &action : m_actions)
        if ((wanted.isEmpty() || clash(QLatin1String(action.group), QLatin1String(wanted)))
            && m_keys.value(QLatin1String(action.id)).contains(keyText))
            return QLatin1String(action.id);
    return {};
}

QString Shortcuts::groupOf(const QString &action) const {
    for (const Action &known : m_actions)
        if (action == QLatin1String(known.id)) return QLatin1String(known.group);
    return {};
}

// from every action it would clash with
void Shortcuts::takeKey(const QString &action, const QString &keyText) {
    const QByteArray group = groupOf(action).toLatin1();
    for (const Action &other : std::as_const(m_actions)) {
        const QString id = QLatin1String(other.id);
        if (id != action && clash(QLatin1String(other.group), QLatin1String(group)) && m_keys[id].removeAll(keyText) > 0)
            save(id);
    }
}

void Shortcuts::bind(const QString &action, const QString &keyText) {
    if (!m_keys.contains(action) || keyText.isEmpty() || m_keys[action] == QStringList{keyText}) return;
    takeKey(action, keyText);
    m_keys[action] = {keyText};
    save(action);
    emit changed();
}

void Shortcuts::addKey(const QString &action, const QString &keyText) {
    if (!m_keys.contains(action) || keyText.isEmpty() || m_keys[action].contains(keyText)) return;
    takeKey(action, keyText);
    m_keys[action].append(keyText);
    save(action);
    emit changed();
}

void Shortcuts::restore(const QVariantMap &bindings) {
    for (auto it = bindings.cbegin(); it != bindings.cend(); ++it) {
        if (!m_keys.contains(it.key())) continue;
        m_keys[it.key()] = it.value().toStringList();
        save(it.key());
    }
    emit changed();
}

// only this action's own free defaults come back; actions it took keys from keep their rows
void Shortcuts::reset(const QString &action) {
    if (!m_keys.contains(action)) return;
    Settings::instance().remove(kGroup + action);
    load();
    emit changed();
}

void Shortcuts::resetAll() {
    for (const Action &action : std::as_const(m_actions)) Settings::instance().remove(kGroup + QLatin1String(action.id));
    load();
    emit changed();
}

QVariantMap Shortcuts::bindings() const {
    QVariantMap map;
    for (auto it = m_keys.cbegin(); it != m_keys.cend(); ++it) map.insert(it.key(), it.value());
    return map;
}

QVariantList Shortcuts::actions() const {
    QVariantList list;
    for (const Action &action : m_actions) {
        const QString id = QLatin1String(action.id);
        list.append(QVariantMap{{"id", id}, {"group", QLatin1String(action.group)},
                                {"custom", m_keys.value(id) != action.defaults}});
    }
    return list;
}

void Shortcuts::save(const QString &action) {
    // QSettings reads an empty list back as nothing, which would bring the defaults back
    const QStringList keys = m_keys.value(action);
    Settings::instance().setValue(kGroup + action, keys.isEmpty() ? QVariant(QString()) : QVariant(keys));
}
