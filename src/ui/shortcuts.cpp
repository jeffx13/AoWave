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

// the player's and Browse's keys never meet, so they may share one; the app's work everywhere
bool clash(QLatin1String a, QLatin1String b) {
    return a == b || a == QLatin1String("app") || b == QLatin1String("app");
}

}

Shortcuts::Shortcuts(QObject *parent) : QObject(parent) {
    // where its keys work, the card Settings lists it on, and its keys at first
    m_actions = {
        {"playPause", "player", "playback", {"Space", "Clear"}},
        {"seekBack", "player", "playback", {"Left", "Z"}},
        {"seekForward", "player", "playback", {"Right", "X"}},
        {"skipBack", "player", "playback", {"End", "Ctrl+Z"}},
        {"skipForward", "player", "playback", {"PgDown", "Ctrl+X"}},
        {"frameStep", "player", "playback", {"."}},
        {"frameBackStep", "player", "playback", {","}},
        // no key, since S is Slower, beside D for Faster
        {"skipSegment", "player", "playback", {}},
        {"abLoop", "player", "playback", {"L"}},
        {"previousEpisode", "player", "episodes", {"Home", "Ctrl+S"}},
        {"nextEpisode", "player", "episodes", {"PgUp", "Ctrl+D"}},
        {"previousPlaylist", "player", "episodes", {"Ctrl+Shift+S"}},
        {"nextPlaylist", "player", "episodes", {"Ctrl+Shift+D"}},
        {"previousChapter", "player", "episodes", {"Ctrl+Left"}},
        {"nextChapter", "player", "episodes", {"Ctrl+Right"}},
        {"volumeUp", "player", "sound", {"Up", "Q"}},
        {"volumeDown", "player", "sound", {"Down", "A"}},
        {"mute", "player", "sound", {"M"}},
        {"faster", "player", "sound", {"+", "D"}},
        {"slower", "player", "sound", {"-", "S"}},
        {"doubleSpeed", "player", "sound", {"R"}},
        {"subtitles", "player", "subtitles", {"C"}},
        {"danmaku", "player", "subtitles", {"V"}},
        {"subtitlesEarlier", "player", "subtitles", {"Ctrl+["}},
        {"subtitlesLater", "player", "subtitles", {"Ctrl+]"}},
        {"previousLine", "player", "subtitles", {}},
        {"lineAgain", "player", "subtitles", {}},
        {"nextLine", "player", "subtitles", {}},
        {"subtitlesBlur", "player", "subtitles", {}},
        {"subtitlesHold", "player", "subtitles", {}},
        {"audioEarlier", "player", "sound", {"Ctrl+-"}},
        {"audioLater", "player", "sound", {"Ctrl+=", "Ctrl++"}},
        {"deband", "player", "picture", {"B"}},
        {"debandFull", "player", "picture", {"Ctrl+B"}},
        {"upscalerAnime4k", "player", "picture", {"Ctrl+1"}},
        {"upscalerVsr", "player", "picture", {"Ctrl+3"}},
        {"upscalerArtCnn", "player", "picture", {"Ctrl+4"}},
        {"upscalerArtCnnFast", "player", "picture", {"Ctrl+5"}},
        {"upscalerOff", "player", "picture", {"Ctrl+0"}},
        {"pictureCompare", "player", "picture", {}},
        {"fullscreen", "player", "window", {"F"}},
        {"pip", "player", "window", {"Ctrl+A"}},
        {"leave", "player", "window", {"Esc"}},
        {"panel", "player", "window", {"G"}},
        {"playlist", "player", "episodes", {"P"}},
        {"searchList", "player", "episodes", {"Ctrl+F"}},
        {"title", "player", "window", {"Tab", "*"}},
        {"peek", "player", "window", {"/"}},
        {"screenshot", "player", "picture", {"F12"}},
        {"copyFrame", "player", "picture", {"Ctrl+F12"}},
        {"copyLink", "player", "files", {"Ctrl+C"}},
        {"openFile", "player", "files", {"E"}},
        {"openFolder", "player", "files", {"Ctrl+E"}},
        {"openDownloads", "player", "files", {"Ctrl+Shift+E"}},
        {"openClipboard", "player", "files", {"Ctrl+V"}},
        {"sortLatest", "browse", "browse", {"L"}},
        {"sortPopular", "browse", "browse", {"P"}},
        {"sortRated", "browse", "browse", {"R"}},
        {"sortAdded", "browse", "browse", {"N"}},
        {"sortMenu", "browse", "browse", {"S"}},
        {"filters", "browse", "browse", {"F"}},
        {"resetFilters", "browse", "browse", {"X"}},
        {"back", "app", "pages", {"Alt+Left"}},
        {"forward", "app", "pages", {"Alt+Right"}},
        {"nextPage", "app", "pages", {"Ctrl+Tab"}},
        {"previousPage", "app", "pages", {"Ctrl+Shift+Tab"}},
        {"pageSearch", "app", "pages", {"1"}},
        {"pageInfo", "app", "pages", {"2"}},
        {"pageLibrary", "app", "pages", {"3"}},
        {"pagePlayer", "app", "pages", {"4"}},
        {"pageDownloads", "app", "pages", {"5"}},
        {"pageHistory", "app", "pages", {"6"}},
        {"pageLogs", "app", "pages", {"7"}},
        {"pageSettings", "app", "pages", {"8"}},
        {"quickSearch", "app", "everywhere", {"Ctrl+K"}},
        {"reload", "app", "everywhere", {"Ctrl+R"}},
        {"toggleWatched", "app", "everywhere", {"W"}},
        {"bossKey", "app", "everywhere", {"Ctrl+Q"}},
        {"bossScreen", "app", "everywhere", {"Ctrl+Space"}},
        {"close", "app", "everywhere", {"Ctrl+W"}},
    };
    for (Action &action : m_actions)
        for (QString &key : action.defaults) key = normalized(key);
    load();
    s_current = this;
    // settings.ini edited by hand, since the app's own saves announce nothing
    connect(&Settings::instance(), &Settings::settingsChanged, this, [this] {
        const QHash<QString, QStringList> before = m_keys;
        load();
        if (m_keys != before) emit changed();
    });
}

// saved keys stand, an empty list meaning none; others get defaults no saved key holds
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
        // normalised like key presses; a key hand-saved for two actions stays with the first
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

void Shortcuts::takeKey(const QString &action, const QString &keyText) {
    const QByteArray group = groupOf(action).toLatin1();
    for (const Action &other : std::as_const(m_actions)) {
        const QString id = QLatin1String(other.id);
        if (id != action && clash(QLatin1String(other.group), QLatin1String(group)) && m_keys[id].removeAll(keyText) > 0)
            save(id);
    }
}

void Shortcuts::setKey(const QString &action, const QString &keyText, const QString &old) {
    if (!m_keys.contains(action) || keyText.isEmpty() || m_keys[action].contains(keyText)) return;
    takeKey(action, keyText);
    QStringList &keys = m_keys[action];
    if (const auto at = keys.indexOf(old); at >= 0) keys[at] = keyText;
    else keys.append(keyText);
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

// its defaults come back from whichever action holds them by now
void Shortcuts::reset(const QString &action) {
    const auto own = std::ranges::find_if(m_actions, [&](const Action &known) { return action == QLatin1String(known.id); });
    if (own == m_actions.cend()) return;
    const QHash<QString, QStringList> before = m_keys;
    for (const QString &key : own->defaults) takeKey(action, key);
    Settings::instance().remove(kGroup + action);
    // an action this leaves without any key gets its own defaults back too
    for (const Action &other : std::as_const(m_actions))
        if (const QString id = QLatin1String(other.id); m_keys.value(id).isEmpty() && !before.value(id).isEmpty())
            Settings::instance().remove(kGroup + id);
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
        list.append(QVariantMap{{"id", id}, {"group", QLatin1String(action.group)}, {"card", QLatin1String(action.card)}, {"defaults", action.defaults},
                                {"custom", m_keys.value(id) != action.defaults}});
    }
    return list;
}

void Shortcuts::save(const QString &action) {
    // QSettings reads an empty list back as nothing, which would bring the defaults back
    const QStringList keys = m_keys.value(action);
    Settings::instance().setValue(kGroup + action, keys.isEmpty() ? QVariant(QString()) : QVariant(keys));
}
