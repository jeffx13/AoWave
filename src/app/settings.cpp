#include "app/settings.h"
#include "media/player/danmaku.h"
#include "app/mainwindow.h"
#include "net/client.h"
#include "system/platform.h"
#include <QNetworkProxyFactory>
#include <QCryptographicHash>
#include <QCoreApplication>
#include <QDir>
#include <QStandardPaths>
#include <QNetworkProxy>
#include <QUrl>
#include <QRegularExpression>
#include <QFile>
#include <QFileInfo>
#include <QFontDatabase>
#include <QMetaProperty>
#include <optional>
#include <QSet>
#include <QGuiApplication>
#include <QFont>
#include <cmath>

static const QLatin1String kDownloadDirKey("download/dir");

QString Config::linkKey(const char *prefix, const QString &link) {
    const QByteArray digest = QCryptographicHash::hash(link.toUtf8(), QCryptographicHash::Sha1).toHex();
    return QLatin1String(prefix) + QLatin1String(digest.first(16));
}

void Settings::syncDanmakuOptions() const {
    DanmakuOptions o;
    o.enabled      = danmakuEnabled();
    o.opacityPct   = danmakuOpacity();
    o.fontScalePct = danmakuFontScale();
    o.speedPct     = danmakuSpeed();
    o.areaPct      = danmakuArea();
    o.atOnce       = danmakuAtOnce();
    const QList<int> likes = danmakuLikes();
    std::copy(likes.cbegin(), likes.cend(), o.minLikes.begin());
    o.minWeight    = danmakuMinWeight();
    o.font         = danmakuFont();
    o.bold         = danmakuBold();
    o.outline      = danmakuOutline();
    o.blockScroll  = danmakuBlockScroll();
    o.blockTop     = danmakuBlockTop();
    o.blockBottom  = danmakuBlockBottom();
    o.blockColour  = danmakuBlockColour();
    o.blockRepeat  = danmakuBlockRepeat();
    o.blockSpecial = danmakuBlockSpecial();
    o.avoidSubs    = danmakuAvoidSubs();
    for (const QString &line : danmakuBlockWords().split(QLatin1Char('\n')))
        if (const QString word = line.trimmed(); !word.isEmpty()) o.blockWords << word;
    DanmakuOptions::set(o);
}

static std::pair<qint64, qint64> fileStamp() {
    const QFileInfo file(Settings::iniPath());
    return {file.size(), file.lastModified().toMSecsSinceEpoch()};
}

// what other threads read
void Settings::mirror() {
    s_preferDub.store(get(Config::PreferDub), std::memory_order_relaxed);
    s_watchedPercent.store(get(Config::WatchedPercent), std::memory_order_relaxed);
    s_maxHeight.store(get(Config::MaxHeight), std::memory_order_relaxed);
    s_lenientTls.store(get(Config::LenientTls), std::memory_order_relaxed);
    syncDanmakuOptions();
    applyProxySettings(activeProxy());
    Client::setRelay(chinaRelay());
}

Settings::Settings() : m_settings(iniPath(), QSettings::IniFormat) {
    mirror();

    if (QFile file(iniPath()); !file.exists()) {
        (void)file.open(QIODevice::WriteOnly);
        m_settings.setValue(QLatin1String(Config::UiLanguage.path), windowsLanguage());
    }
    m_fileStamp = fileStamp();
    m_settings.installEventFilter(this);
    m_fileWatcher.addPath(iniPath());
    // an editor saves in steps, so the file is read once it settles
    m_reloadTimer.setSingleShot(true);
    m_reloadTimer.setInterval(300);
    connect(&m_fileWatcher, &QFileSystemWatcher::fileChanged, &m_reloadTimer, qOverload<>(&QTimer::start));
    connect(&m_reloadTimer, &QTimer::timeout, this, [this] {
        syncFile();
        if (const QString path = iniPath(); !m_fileWatcher.files().contains(path) && QFileInfo::exists(path))
            m_fileWatcher.addPath(path);
    });
    // danmaku show in Simplified forms only with the bundled font
    connect(this, &Settings::appFontChanged, this, &Settings::danmakuStyleChanged);
    connect(this, &Settings::uiLanguageChanged, this, &Settings::simplifyChineseChanged);
}

// QSettings also syncs by itself on the event loop's next pass after a change
bool Settings::eventFilter(QObject *object, QEvent *event) {
    if (object == &m_settings && event->type() == QEvent::UpdateRequest) syncFile();
    return QObject::eventFilter(object, event);
}

// whichever sync comes first reads in another writer's edit, so each one looks for it
void Settings::syncFile() {
    const auto values = [this] {
        QVariantMap all;
        for (const QString &key : m_settings.allKeys()) all.insert(key, m_settings.value(key));
        return all;
    };
    const bool edited = fileStamp() != m_fileStamp;
    const QVariantList shown = edited ? shownNow() : QVariantList();
    const QVariantMap before = edited ? values() : QVariantMap();
    m_settings.sync();
    m_fileStamp = fileStamp();
    if (edited && values() != before) announce(shown);
}

QVariantList Settings::shownNow() const {
    QVariantList shown;
    const QMetaObject *meta = metaObject();
    for (int i = meta->propertyOffset(); i < meta->propertyCount(); ++i) shown << meta->property(i).read(this);
    return shown;
}

void Settings::announce(const QVariantList &shown) {
    mirror();
    const QMetaObject *meta = metaObject();
    const int first = meta->propertyOffset();
    QSet<int> told;
    bool danmaku = false;
    for (int i = first; i < meta->propertyCount(); ++i) {
        const QMetaProperty property = meta->property(i);
        if (!property.hasNotifySignal() || property.read(this) == shown.at(i - first)) continue;
        danmaku |= QByteArrayView(property.name()).startsWith("danmaku");
        if (!told.contains(property.notifySignalIndex())) {
            told.insert(property.notifySignalIndex());
            property.notifySignal().invoke(this);
        }
    }
    if (danmaku) emit danmakuStyleChanged();
    emit settingsChanged();
}

Settings &Settings::instance() {
    static Settings s_instance;
    return s_instance;
}

static QString madeDir(const QString &path) {
    QDir().mkpath(path);
    return path;
}

QString Settings::dataDir() {
    static const QString dir = madeDir(qEnvironmentVariableIsSet("AOWAVE_DATA_DIR") ? qEnvironmentVariable("AOWAVE_DATA_DIR")
                                                                                      : Platform::exeDir() + QStringLiteral("/data"));
    return dir;
}

QString Settings::logDir() {
    static const QString dir = madeDir(dataDir() + QStringLiteral("/logs"));
    return dir;
}

QString Settings::iniPath() { return dataDir() + QStringLiteral("/settings.ini"); }

QString Settings::picturesDir() {
    return Platform::quiet() || s_ownPictures.load(std::memory_order_relaxed)
               ? dataDir() + QStringLiteral("/pictures")
               : QStandardPaths::writableLocation(QStandardPaths::PicturesLocation);
}

QMap<QString, QString> Settings::section(const Config::Section &path) const {
    const QString prefix = QLatin1String(path.path) + QLatin1Char('/');
    QMap<QString, QString> values;
    for (const QString &key : m_settings.allKeys()) {
        if (!key.startsWith(prefix) || key.indexOf(QLatin1Char('/'), prefix.size()) >= 0) continue;
        const QVariant value = m_settings.value(key);
        const QString text = value.metaType().id() == QMetaType::QStringList ? value.toStringList().join(QLatin1Char(',')) : value.toString();
        if (!text.isEmpty()) values.insert(key.mid(prefix.size()), text);
    }
    return values;
}

void Settings::setSection(const Config::Section &path, const QMap<QString, QString> &values) {
    const QString prefix = QLatin1String(path.path) + QLatin1Char('/');
    // an empty value clears its key, as section() reads one as absent
    for (const QString &key : m_settings.allKeys())
        if (key.startsWith(prefix) && key.indexOf(QLatin1Char('/'), prefix.size()) < 0 && values.value(key.mid(prefix.size())).isEmpty())
            m_settings.remove(key);
    for (auto it = values.constBegin(); it != values.constEnd(); ++it)
        if (!it.value().isEmpty()) m_settings.setValue(prefix + it.key(), it.value());
}

static QString choicePath(const QString &key, const QString &what) {
    return QStringLiteral("choices/") + key + QLatin1Char('/') + what;
}

QVariant Settings::choice(const QString &show, const QString &what) const {
    if (show.isEmpty()) return {};
    const QString path = choicePath(choiceKey(show), what);
    const auto unkept = m_unkept.constFind(path);
    return unkept == m_unkept.cend() ? m_settings.value(path) : *unkept;
}

// a show with only its link, name and time left holds no choice
void Settings::tidyChoices(const QString &key) {
    const QList<ShowChoices> all = choices();
    if (std::none_of(all.cbegin(), all.cend(), [&](const ShowChoices &one) { return one.key == key; }))
        m_settings.remove(QStringLiteral("choices/") + key);
}

void Settings::setChoice(const QString &show, const QString &what, const QVariant &value) {
    if (show.isEmpty()) return;
    const QString key = choiceKey(show), path = choicePath(key, what);
    if (value.toString().isEmpty()) {
        m_unkept.remove(path);
        if (!m_settings.contains(path)) return;
        m_settings.remove(path);
        tidyChoices(key);
        emit storedChanged();
        return;
    }
    if (!keepChoices()) {
        m_unkept.insert(path, value);
        return;
    }
    m_unkept.remove(path);
    if (m_settings.value(path).toString() == value.toString()) return;
    m_settings.setValue(path, value);
    m_settings.setValue(choicePath(key, QStringLiteral("link")), show);
    if (const QString title = showTitle ? showTitle(show) : QString(); !title.isEmpty())
        m_settings.setValue(choicePath(key, QStringLiteral("title")), title);
    m_settings.setValue(choicePath(key, QStringLiteral("changedAt")), QDateTime::currentSecsSinceEpoch());
    emit storedChanged();
}

QList<Settings::ShowChoices> Settings::choices() const {
    static const QString prefix = QStringLiteral("choices/");
    QMap<QString, ShowChoices> shows;
    for (const QString &path : m_settings.allKeys()) {
        if (!path.startsWith(prefix)) continue;
        const QString key = path.section(QLatin1Char('/'), 1, 1), what = path.section(QLatin1Char('/'), 2, 2);
        ShowChoices &show = shows[key];
        show.key = key;
        if (what == QLatin1String("link")) show.link = m_settings.value(path).toString();
        else if (what == QLatin1String("title")) show.title = m_settings.value(path).toString();
        else if (what == QLatin1String("changedAt")) show.changedAt = m_settings.value(path).toLongLong();
        else if (!show.kinds.contains(what)) show.kinds << what;
    }
    QList<ShowChoices> all;
    for (const ShowChoices &show : std::as_const(shows))
        if (!show.kinds.isEmpty()) all << show;
    return all;
}

QVariantMap Settings::takeChoices(const QStringList &keys) {
    QVariantMap taken;
    const QStringList all = m_settings.allKeys();
    for (const QString &key : keys) {
        const QString group = QStringLiteral("choices/") + key;
        for (const QString &path : all)
            if (path.startsWith(group + QLatin1Char('/'))) taken.insert(path, m_settings.value(path));
        m_unkept.removeIf([&](QVariantMap::iterator it) { return it.key().startsWith(group + QLatin1Char('/')); });
        m_settings.remove(group);
    }
    if (!taken.isEmpty()) emit storedChanged();
    return taken;
}

void Settings::restoreChoices(const QVariantMap &taken) {
    for (auto it = taken.cbegin(); it != taken.cend(); ++it)
        if (it.key().startsWith(QLatin1String("choices/")) && !m_settings.contains(it.key())) m_settings.setValue(it.key(), it.value());
    if (!taken.isEmpty()) emit storedChanged();
}

void Settings::moveChoices(const QString &from, const QString &to, const QString &tracks) {
    const QString key = choiceKey(to), old = choiceKey(from);
    if (old == key) return;
    const auto follow = [&](const QVariantMap &picks, const auto &put) {
        for (auto it = picks.cbegin(); it != picks.cend(); ++it) {
            const QString what = it.key().section(QLatin1Char('/'), 2);
            const bool isTracks = what == QLatin1String(Choice::Tracks);
            if (!it.key().startsWith(choicePath(old, {})) || what == QLatin1String(Choice::Reversed)
                || what.startsWith(QLatin1String("subtitles/")) || (isTracks && tracks.isEmpty())) continue;
            put(choicePath(key, what), what == QLatin1String("link") ? to : isTracks ? tracks : it.value());
        }
    };
    follow(QVariantMap(m_unkept), [this](const QString &path, const QVariant &value) { m_unkept.insert(path, value); });
    const QVariantMap taken = takeChoices({old});
    follow(taken, [this](const QString &path, const QVariant &value) { m_settings.setValue(path, value); });
    if (taken.isEmpty()) return;
    tidyChoices(key);
    emit storedChanged();
}

// sign-ins, which a proxy address can hold, and this PC's own state
static bool staysHere(const QString &key) {
    static const QRegularExpression own(QStringLiteral(
        "^(?:iyf/|bilibili/(?:cookies|account|proxy)|network/proxy|mangayomisync/|crash/|update/|providers/checkedAt|trackers/(?!autoPush$))"
        "|(?:key|token|secret|password|cookies?|enc)$"), QRegularExpression::CaseInsensitiveOption);
    return own.match(key).hasMatch();
}

QVariantMap Settings::copied() const {
    QVariantMap values;
    for (const QString &key : m_settings.allKeys())
        if (!staysHere(key)) values.insert(key, m_settings.value(key));
    return values;
}

void Settings::takeCopied(const QVariantMap &values) {
    const QVariantList shown = shownNow();
    for (const QString &key : m_settings.allKeys())
        if (!staysHere(key) && !values.contains(key)) m_settings.remove(key);
    for (auto it = values.cbegin(); it != values.cend(); ++it)
        if (!staysHere(it.key())) m_settings.setValue(it.key(), it.value());
    announce(shown);
    emit storedChanged();
}

QString Settings::toolPath(const QString &name) { return Platform::moduleDir() + QLatin1Char('/') + name; }

QString Settings::blockPatternError(const QString &entry) const {
    if (entry.size() <= 2 || !entry.startsWith(u'/') || !entry.endsWith(u'/')) return {};
    const QRegularExpression pattern(entry.mid(1, entry.size() - 2));
    return pattern.isValid() ? QString() : pattern.errorString();
}

void Settings::prependToHistory(const QString &key, const QString &value, int maxCount) {
    if (value.trimmed().isEmpty() || !keepSearches()) return;
    QStringList list = m_settings.value(key).toStringList();
    list.removeIf([&value](const QString &kept) { return kept.compare(value, Qt::CaseInsensitive) == 0; });
    list.prepend(value);
    while (list.size() > maxCount)
        list.removeLast();
    m_settings.setValue(key, list);
    syncFile();
    emit storedChanged();
}

void Settings::removeFromHistory(const QString &key, const QString &value) {
    QStringList list = m_settings.value(key).toStringList();
    list.removeAll(value);
    m_settings.setValue(key, list);
    syncFile();
    emit storedChanged();
}

void Settings::restoreHistory(const QString &key, const QStringList &before, int maxCount) {
    QStringList list = history(key);
    for (qsizetype i = before.size() - 1, below = list.size(); i >= 0; --i) {
        if (const qsizetype there = list.indexOf(before.at(i), 0, Qt::CaseInsensitive); there >= 0) below = there;
        else list.insert(below, before.at(i));
    }
    m_settings.setValue(key, list.mid(0, maxCount));
    emit storedChanged();
}

QString Settings::subdlLanguages() const {
    if (m_settings.contains(QLatin1String(Config::SubdlLanguages.path))) return get(Config::SubdlLanguages);
    QStringList codes;
    for (const QString &language : {subtitleLanguage(), secondSubtitleLanguage()})
        if (!language.isEmpty() && language != QLatin1String("show")) codes << subdlCodes(language).split(QLatin1Char(','));
    codes.removeDuplicates();
    return codes.isEmpty() ? Config::SubdlLanguages.defaultValue : codes.join(QLatin1Char(','));
}

QString Settings::subdlCodes(const QString &language) {
    static const QHash<QString, QString> several{{"zh", "ZH,ZH_BG"}, {"zh-Hans", "ZH"}, {"zh-Hant", "ZH_BG,ZH"}, {"pt", "PT,BR_PT"}, {"nb", "NO"}};
    return several.value(language, language.section(QLatin1Char('-'), 0, 0).toUpper());
}

void Settings::setSubdlLanguages(const QString &v) {
    const QString value = v.trimmed().toUpper();
    if (value == subdlLanguages()) return;
    set(Config::SubdlLanguages, value);
    emit subdlLanguagesChanged();
    emit settingsChanged();
}

QString Settings::downloadDir() const {
    return m_settings.value(kDownloadDirKey,
                            QStandardPaths::writableLocation(QStandardPaths::DownloadLocation)).toString();
}

void Settings::setDownloadDir(const QString &dir) {
    if (!commitDownloadDir(dir))
        MainWindow::instance().reportError(tr("Could not use %1. Pick a folder you can write to.").arg(dir), tr("Download folder"));
}

void Settings::setProxy(const QString &v) {
    const bool wasEmpty = get(Config::Proxy).isEmpty();
    if (!apply(Config::Proxy, v.trimmed(), &Settings::proxyChanged)) return;
    if (wasEmpty && !v.trimmed().isEmpty()) apply(Config::ProxyEnabled, true, &Settings::proxyEnabledChanged);
    applyProxySettings(activeProxy());
}

void Settings::setChinaRelay(const QString &v) {
    QString address = v.trimmed();
    if (!address.isEmpty() && !address.contains(QLatin1String("://"))) address.prepend(QLatin1String("http://"));
    if (apply(Config::ChinaRelay, address, &Settings::chinaRelayChanged)) Client::setRelay(address);
}

void Settings::setLenientTls(bool v) {
    if (apply(Config::LenientTls, v, &Settings::lenientTlsChanged)) s_lenientTls.store(v, std::memory_order_relaxed);
}

void Settings::setProxyEnabled(bool v) {
    if (apply(Config::ProxyEnabled, v, &Settings::proxyEnabledChanged))
        applyProxySettings(activeProxy());
}

void Settings::setPreferDub(bool v) {
    if (apply(Config::PreferDub, v, &Settings::preferDubChanged))
        s_preferDub.store(v, std::memory_order_relaxed);
}

void Settings::setUiScale(double v) {
    if (!std::isfinite(v)) return;
    v = qBound(0.8, v, 1.4);
    if (qFuzzyCompare(uiScale(), v)) return;
    set(Config::UiScale, v);
    emit uiScaleChanged();
    emit settingsChanged();
}

void Settings::setTextScale(double v) {
    if (!std::isfinite(v)) return;
    v = qBound(0.85, v, 1.35);
    if (qFuzzyCompare(textScale(), v)) return;
    set(Config::TextScale, v);
    emit textScaleChanged();
    emit settingsChanged();
}

QList<int> Settings::danmakuSteps(const QString &kind) {
    if (kind == QLatin1String("speed"))  return {50, 75, 100, 150, 200};
    if (kind == QLatin1String("area"))   return {25, 50, 75, 100};
    if (kind == QLatin1String("likes"))  return {0, 1, 2, 3, 5, 10, 25, 50, 100};
    // nearly every comment Bilibili sends has 9 or 10
    if (kind == QLatin1String("level"))  return {0, 8, 9, 10, 11};
    return {};
}

int Settings::danmakuRoom() const { return DanmakuAss::room(DanmakuOptions::current()); }

QVariantMap Settings::resetDanmakuAppearance() {
    const QVariantMap before{
        {QStringLiteral("opacity"), danmakuOpacity()}, {QStringLiteral("fontScale"), danmakuFontScale()},
        {QStringLiteral("speed"), danmakuSpeed()}, {QStringLiteral("area"), danmakuArea()},
        {QStringLiteral("atOnce"), danmakuAtOnce()}, {QStringLiteral("likes"), QVariant::fromValue(danmakuLikes())},
        {QStringLiteral("minWeight"), danmakuMinWeight()},
        {QStringLiteral("font"), danmakuFont()}, {QStringLiteral("bold"), danmakuBold()},
        {QStringLiteral("outline"), danmakuOutline()}, {QStringLiteral("blockScroll"), danmakuBlockScroll()},
        {QStringLiteral("blockTop"), danmakuBlockTop()}, {QStringLiteral("blockBottom"), danmakuBlockBottom()},
        {QStringLiteral("blockColour"), danmakuBlockColour()}, {QStringLiteral("blockRepeat"), danmakuBlockRepeat()},
        {QStringLiteral("blockSpecial"), danmakuBlockSpecial()}, {QStringLiteral("avoidSubs"), danmakuAvoidSubs()}};
    restoreDanmakuAppearance({});
    return before;
}

void Settings::restoreDanmakuAppearance(const QVariantMap &before) {
    const auto pick = [&before](const char *name, const auto &key) {
        using T = std::decay_t<decltype(key.defaultValue)>;
        const QVariant saved = before.value(QLatin1String(name));
        return saved.isValid() ? saved.value<T>() : key.defaultValue;
    };
    setDanmakuOpacity(pick("opacity", Config::DanmakuOpacity));
    setDanmakuFontScale(pick("fontScale", Config::DanmakuFontScale));
    setDanmakuSpeed(pick("speed", Config::DanmakuSpeed));
    setDanmakuArea(pick("area", Config::DanmakuArea));
    setDanmakuAtOnce(pick("atOnce", Config::DanmakuAtOnce));
    const QList<int> likes = before.value(QStringLiteral("likes")).value<QList<int>>();
    for (int site = 1; site < kDanmakuSites; ++site) setDanmakuLikes(site, likes.value(site));
    setDanmakuMinWeight(pick("minWeight", Config::DanmakuMinWeight));
    setDanmakuFont(pick("font", Config::DanmakuFont));
    setDanmakuBold(pick("bold", Config::DanmakuBold));
    setDanmakuOutline(pick("outline", Config::DanmakuOutline));
    setDanmakuBlockScroll(pick("blockScroll", Config::DanmakuBlockScroll));
    setDanmakuBlockTop(pick("blockTop", Config::DanmakuBlockTop));
    setDanmakuBlockBottom(pick("blockBottom", Config::DanmakuBlockBottom));
    setDanmakuBlockColour(pick("blockColour", Config::DanmakuBlockColour));
    setDanmakuBlockRepeat(pick("blockRepeat", Config::DanmakuBlockRepeat));
    setDanmakuBlockSpecial(pick("blockSpecial", Config::DanmakuBlockSpecial));
    setDanmakuAvoidSubs(pick("avoidSubs", Config::DanmakuAvoidSubs));
}

void Settings::applyProxySettings(const QString &proxyString) {
    // the programs the app runs keep the environment's own proxy while none is set here
    static const auto started = [] {
        QList<std::pair<const char *, std::optional<QByteArray>>> list;
        for (const char *name : {"http_proxy", "https_proxy", "HTTP_PROXY", "HTTPS_PROXY", "no_proxy", "NO_PROXY"})
            list.append({name, qEnvironmentVariableIsSet(name) ? std::optional(qgetenv(name)) : std::nullopt});
        return list;
    }();
    // a bare host:port has no scheme, which QUrl reads as an empty host and ffmpeg ignores
    const QString proxy = proxyString.isEmpty() || proxyString.contains(QLatin1String("://"))
                              ? proxyString : QStringLiteral("http://") + proxyString;
    // the stream relay listens on loopback, which no proxy can reach
    const QByteArray loopback = "127.0.0.1,localhost,::1";
    for (const auto &[name, value] : started) {
        if (!proxy.isEmpty()) {
            const bool bypass = QByteArray(name).toLower() == "no_proxy";
            qputenv(name, bypass ? (value && !value->isEmpty() ? *value + ',' : QByteArray()) + loopback : proxy.toUtf8());
        } else if (value) qputenv(name, *value);
        else qunsetenv(name);
    }
    if (proxy.isEmpty()) {
        QNetworkProxyFactory::setUseSystemConfiguration(true);
        return;
    }
    const QUrl url(proxy);
    const bool socks = url.scheme().startsWith(QLatin1String("socks"));
    QNetworkProxy::setApplicationProxy(QNetworkProxy(socks ? QNetworkProxy::Socks5Proxy : QNetworkProxy::HttpProxy,
        url.host(), quint16(url.port(socks ? 1080 : 8080)), url.userName(), url.password()));
}

QStringList Settings::fontFamilies() const {
    static const QHash<QString, QFontDatabase::WritingSystem> scripts{
        {QStringLiteral("zh_CN"), QFontDatabase::SimplifiedChinese},
        {QStringLiteral("zh_TW"), QFontDatabase::TraditionalChinese},
        {QStringLiteral("ja"),    QFontDatabase::Japanese},
        {QStringLiteral("ko"),    QFontDatabase::Korean}};
    const QString language = uiLanguage();
    if (const auto known = m_fontFamilies.constFind(language); known != m_fontFamilies.cend()) return *known;
    QStringList families = QFontDatabase::families(scripts.value(language, QFontDatabase::Latin));
    families.removeIf([](const QString &family) {
        // the app's own is the default
        return family.startsWith(u'@') || family.startsWith(u"AoWave ") || QFontDatabase::isPrivateFamily(family);
    });
    m_fontFamilies.insert(language, families);
    return families;
}

void Settings::setAppFont(const QString &value) {
    const QString family = value.trimmed();
    if (!family.isEmpty() && !fontFamilies().contains(family)) return;
    apply(Config::AppFont, family, &Settings::appFontChanged);
}

void Settings::setUiLanguage(const QString &value) {
    if (!uiLanguages().contains(value) || !apply(Config::UiLanguage, value, &Settings::uiLanguageChanged)) return;
    const QString font = appFont();
    if (font.isEmpty() || fontFamilies().contains(font)) return;
    apply(Config::AppFont, QString(), &Settings::appFontChanged);
    MainWindow::instance().reportInfo(tr("%1 does not support this language. Switched to the default font.").arg(font));
}

bool Settings::commitMaxSpeed(const QString &text) {
    const QString typed = text.trimmed().toUpper();
    static const QRegularExpression pattern(QStringLiteral(R"(^([0-9]+(?:\.[0-9]+)?)\s*([KMG])(?:I?B)?(?:/S)?$)"));
    const auto match = pattern.match(typed);
    if (!typed.isEmpty() && (!match.hasMatch() || !std::isfinite(match.captured(1).toDouble())
                             || match.captured(1).toDouble() <= 0)) return false;
    apply(Config::MaxSpeed, typed.isEmpty() ? QString() : match.captured(1) + match.captured(2), &Settings::maxSpeedChanged);
    return true;
}

bool Settings::commitDownloadDir(const QString &dir) {
    const QString path = QDir::cleanPath(dir.trimmed());
    const QFileInfo folder(path);
    if (!folder.isDir() || !folder.isWritable()) return false;
    if (path != downloadDir()) {
        m_settings.setValue(kDownloadDirKey, path);
        emit downloadDirChanged();
        emit settingsChanged();
    }
    return true;
}

QString Settings::tempDir() {
    static const QString dir = madeDir(dataDir() + QStringLiteral("/cache"));
    return dir;
}
