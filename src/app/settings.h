#pragma once
#include "app/qmlsingleton.h"
#include <QString>
#include <QStringList>
#include <QObject>
#include <QSettings>
#include <QFileSystemWatcher>
#include <QTimer>
#include <QVariant>
#include <QLocale>
#include <QMap>
#include <QCoreApplication>
#include <atomic>
#include <functional>

namespace Config {

template <typename T>
struct Key {
    const char *path;
    T defaultValue;
};

struct Section {
    const char *path;
};

inline const Key<int>     Volume      {"player/volume", 100};
inline const Key<double>  Speed       {"player/speed", 1.0};
inline const Key<bool>    Ytdl        {"player/ytdl", false};
inline const Key<int>     SubFontSize {"player/subFontSize", 40};
inline const Key<int>     SubPos      {"player/subPos", 100};
inline const Key<QString> SubFont           {"subtitles/font", QString()};
inline const Key<QString> SubColor          {"subtitles/color", QStringLiteral("#FFFFFF")};
inline const Key<bool>    SubBold           {"subtitles/bold", false};
inline const Key<double>  SubOutline        {"subtitles/outline", 1.6};
inline const Key<double>  SubShadow         {"subtitles/shadow", 1.0};
inline const Key<int>     SubBackground     {"subtitles/background", 0};
inline const Key<bool>    SubOverrideStyled {"subtitles/overrideStyled", false};
// percent of the first line's size
inline const Key<int>     SubSecondSize     {"subtitles/secondSize", 75};
inline const Key<QString> SubSecondColor    {"subtitles/secondColor", QStringLiteral("#FFE08A")};
inline const Key<bool>    SubSecondBlur     {"subtitles/secondBlur", false};
inline const Key<int>     PictureBrightness {"picture/brightness", 0};
inline const Key<int>     PictureContrast   {"picture/contrast", 0};
inline const Key<int>     PictureSaturation {"picture/saturation", 0};
inline const Key<int>     PictureGamma      {"picture/gamma", 0};
inline const Key<bool>    PictureDeband     {"picture/deband", false};
inline const Key<bool>    SmoothMotion      {"picture/smoothMotion", true};
inline const Key<QString> PictureUpscaler   {"picture/upscaler", QString()};
inline const Key<bool>    PictureTooDark    {"picture/tooDark", false};
inline const Key<bool>    PreferDub   {"player/preferDub", false};
inline const Key<bool>    AniSkip     {"player/aniskip", true};
inline const Key<bool>    AniSkipAuto {"player/aniskipAuto", false};
inline const Key<bool>    NormalizeAudio {"player/normalizeAudio", false};
inline const Key<int>     WatchedPercent {"player/watchedPercent", 80};
inline const Key<int>     SeekShort {"player/seekShort", 5};
inline const Key<int>     SeekLong  {"player/seekLong", 90};
inline const Key<int>     AfterEpisode {"player/afterEpisode", 0};
inline const Key<int>     PanelOpacity {"player/panelOpacity", 95};
inline const Key<bool>    ListsFollow  {"player/listsFollow", true};
inline const Key<QString> AudioLanguage    {"player/audioLanguage", QString()};
inline const Key<QString> SubtitleLanguage {"player/subtitleLanguage", QString()};
// "show" is whatever the show is spoken in
inline const Key<QString> SecondSubtitleLanguage {"player/secondSubtitleLanguage", QString()};
inline const Key<int>     SubtitleMode     {"player/subtitleMode", 0};

inline const Key<bool>    DanmakuEnabled     {"danmaku/enabled", true};
inline const Key<int>     DanmakuOpacity     {"danmaku/opacity", 80};
inline const Key<int>     DanmakuFontScale   {"danmaku/fontScale", 100};
inline const Key<int>     DanmakuSpeed       {"danmaku/speed", 100};
inline const Key<int>     DanmakuArea        {"danmaku/area", 75};
// 0 is all that fit
inline const Key<int>     DanmakuAtOnce      {"danmaku/atOnce", 0};
// the likes a comment needs, in DanmakuSite's order
inline const Key<int>     DanmakuLikes[]     {{"danmaku/likes/bilibili", 0}, {"danmaku/likes/tencent", 0},
                                              {"danmaku/likes/iqiyi", 0}, {"danmaku/likes/mango", 0},
                                              {"danmaku/likes/youku", 0}, {"danmaku/likes/acfun", 0}, {"danmaku/likes/douyin", 0},
                                              {"danmaku/likes/sohu", 0}};
inline const Key<int>     DanmakuMinWeight   {"danmaku/minWeight", 0};
inline const Key<QString> DanmakuFont        {"danmaku/font", QStringLiteral("Microsoft YaHei")};
inline const Key<bool>    DanmakuBold        {"danmaku/bold", false};
inline const Key<int>     DanmakuOutline     {"danmaku/outline", 1};
inline const Key<bool>    DanmakuBlockScroll {"danmaku/blockScroll", false};
inline const Key<bool>    DanmakuBlockTop    {"danmaku/blockTop", false};
inline const Key<bool>    DanmakuBlockBottom {"danmaku/blockBottom", false};
inline const Key<bool>    DanmakuBlockColour {"danmaku/blockColour", false};
inline const Key<bool>    DanmakuBlockRepeat {"danmaku/blockRepeat", true};
inline const Key<bool>    DanmakuBlockSpecial {"danmaku/blockSpecial", false};
inline const Key<bool>    DanmakuAvoidSubs   {"danmaku/avoidSubs", true};
// one word or /pattern/ per line
inline const Key<QString> DanmakuBlockWords  {"danmaku/blockWords", QString()};

inline const Key<int>     SkipOPStart  {"skip/fallbackOPStart", 0};
inline const Key<int>     SkipOPLength {"skip/fallbackOPLength", 90};
inline const Key<int>     SkipEDLength {"skip/fallbackEDLength", 90};

inline const Key<QString> ThemeName   {"ui/theme", QStringLiteral("wave")};
// day, night or clock
inline const Key<QString> Daylight    {"ui/daylight", QStringLiteral("clock")};
// what passes through a page now and then
inline const Key<bool>    Visitors    {"ui/visitors", true};
// its name and "latitude,longitude"
inline const Key<QString> Town        {"ui/town", QString()};
inline const Key<QString> TownAt      {"ui/townAt", QString()};
inline const Key<bool>    Sounds      {"ui/sounds", true};
inline const Key<int>     SoundVolume {"ui/soundVolume", 50};
inline const Key<double>  UiScale     {"ui/scale", 1.0};
// scales text alone, on top of UiScale
inline const Key<double>  TextScale   {"ui/textScale", 1.0};
inline const Key<int>     CardSize    {"ui/cardSize", 125};
inline const Key<bool>    LibraryRows {"ui/libraryRows", false};
inline const Key<bool>    UnwatchedOnly {"library/unwatchedOnly", false};
// a variety show's extras and trailers, passed over everywhere when off
inline const Key<bool>    ShowExtras  {"library/extras", true};
inline const Key<bool>    ContinueStrip {"ui/continueStrip", true};
// History as one show per line, else as two columns
inline const Key<bool>    HistoryLines {"ui/historyLines", true};
inline const Key<bool>    MiniPlayer  {"player/miniPlayer", true};
inline const Key<int>     MiniCorner  {"player/miniCorner", 3};
inline const Key<int>     MiniWidth   {"player/miniWidth", 400};
inline const Key<bool>    AutoPip     {"player/autoPip", true};
inline const Key<QString> AppFont     {"ui/font", QString()};
inline const Key<bool>    SimplifyChinese {"ui/simplifyChinese", true};
inline const Key<int>     WindowWidth  {"ui/windowWidth", 1280};
inline const Key<int>     WindowHeight {"ui/windowHeight", 800};
inline const Key<QString> UiLanguage  {"ui/language", QStringLiteral("en")};
inline const Key<bool>    SeekPreviews {"player/seekPreviews", true};
inline const Key<bool>    ReduceMotion {"ui/reduceMotion", false};
inline const Key<QString> YtdlpJsRuntime {"ytdlp/jsRuntime", QString()};

// shows History keeps; 0 keeps every one
inline const Key<int>     HistoryLimit {"history/limit", 500};

inline const Key<QString> Proxy         {"network/proxy", QString()};
// lenient loads distrusted certificates, but sign-ins and cookies are always verified
inline const Key<bool>    LenientTls    {"network/lenientTls", true};
inline const Key<bool>    ProxyEnabled  {"network/proxyEnabled", false};

inline const Key<QString> MaxSpeed      {"download/maxSpeed", QString()};
inline const Key<int>     MaxDownloads  {"download/maxConcurrent", 4};
// the tallest video played or downloaded by default; 0 is the best there is
inline const Key<int>     MaxHeight     {"video/maxHeight", 0};
inline const Key<bool>    DownloadDanmaku {"download/danmaku", false};
inline const Key<bool>    DeleteWatched {"download/deleteWatched", false};

inline const Key<QString> UpdateDismissed {"update/dismissed", QString()};
inline const Key<bool>    UpdateCheck   {"update/check", true};

inline const Key<QString> SubdlApiKey {"subtitles/subdlApiKey", QString()};
inline const Key<QString> JimakuApiKey {"subtitles/jimakuApiKey", QString()};
inline const Key<QString> SubdlLanguages {"subtitles/subdlLanguages", QStringLiteral("EN")};

inline const Key<bool>    DiscordEnabled  {"discord/enabled", true};
inline const Key<bool>    DiscordPrivate  {"discord/private", false};
inline const Key<QString> DiscordClientId {"discord/clientId", QStringLiteral("1518260245552566283")};

inline const Key<bool>    BilibiliSync    {"bilibili/syncProgress", false};
inline const Key<QString> BilibiliAccount {"bilibili/account", QString()};
inline const Section      BilibiliCookies {"bilibili/cookies"};
inline const Section      IyfSession      {"iyf/auth"};
inline const Section      ServerPicks     {"servers/picked"};
// the phone's sources read this key too (dev/mangayomi/serve.py)
inline const Key<QString> ChinaRelay      {"bilibili/proxy", QString()};
inline const Key<QString> BilibiliCdnHost {"bilibili/cdnHost", QString()};

inline const Key<QStringList> ProviderOrder {"providers/order", QStringList()};
inline const Key<qint64>      ProvidersChecked {"providers/checkedAt", 0};

inline const Key<bool>    EpisodeNotifications {"notifications/newEpisodes", true};

inline const Key<bool>    TrackerAutoPush {"trackers/autoPush", true};

// when off, what is kept stays until deleted and nothing new is added
inline const Key<bool>    KeepHistory    {"keep/history", true};
inline const Key<bool>    KeepStatistics {"keep/statistics", true};
inline const Key<bool>    KeepSearches   {"keep/searches", true};
inline const Key<bool>    KeepChoices    {"keep/choices", true};

// SHA-1 because Qt does not keep qHash stable across versions
QString linkKey(const char *prefix, const QString &link);

}

namespace Choice {
inline constexpr char Tracks[]     = "tracks";
inline constexpr char Skips[]      = "skips";       // the opening and ending set by hand
inline constexpr char SkipShow[]   = "skipShow";    // the MyAnimeList entry AniSkip is asked about
inline constexpr char SkipSearch[] = "skipSearch";
inline constexpr char SkipOffset[] = "skipOffset";
inline constexpr char Reversed[]   = "reversed";
inline constexpr char NoRewatch[]  = "noRewatch";   // an offer to count one went by
// the subtitles added to one episode, which were on when it was last watched
inline QString episodeSubtitles(const QString &episodeLink) { return Config::linkKey("subtitles/", episodeLink); }
}

class Settings : public QObject
{
    Q_OBJECT
    // set through Library::setHistoryLimit, which drops the shows past it
    Q_PROPERTY(int     historyLimit    READ historyLimit    NOTIFY historyLimitChanged)
    Q_PROPERTY(bool    mpvYtdlEnabled  READ mpvYtdlEnabled  WRITE setMpvYtdlEnabled  NOTIFY mpvYtdlEnabledChanged)
    Q_PROPERTY(QString chinaRelay      READ chinaRelay      WRITE setChinaRelay      NOTIFY chinaRelayChanged)
    Q_PROPERTY(QString proxy           READ proxy           WRITE setProxy           NOTIFY proxyChanged)
    Q_PROPERTY(bool    lenientTls      READ lenientTlsSetting WRITE setLenientTls    NOTIFY lenientTlsChanged)
    Q_PROPERTY(bool    proxyEnabled    READ proxyEnabled    WRITE setProxyEnabled    NOTIFY proxyEnabledChanged)
    Q_PROPERTY(QString downloadDir     READ downloadDir     WRITE setDownloadDir     NOTIFY downloadDirChanged)
    Q_PROPERTY(QString maxSpeed        READ maxSpeed                                 NOTIFY maxSpeedChanged)
    Q_PROPERTY(int maxHeight READ maxHeight WRITE setMaxHeight NOTIFY maxHeightChanged)
    Q_PROPERTY(bool downloadDanmaku READ downloadDanmaku WRITE setDownloadDanmaku NOTIFY downloadDanmakuChanged)
    Q_PROPERTY(bool deleteWatched READ deleteWatched WRITE setDeleteWatched NOTIFY deleteWatchedChanged)
    Q_PROPERTY(int     subFontSize     READ subFontSize     WRITE setSubFontSize     NOTIFY subFontSizeChanged)
    Q_PROPERTY(int     subPos          READ subPos          WRITE setSubPos          NOTIFY subPosChanged)
    Q_PROPERTY(QString subFont         READ subFont         WRITE setSubFont         NOTIFY subStyleChanged)
    Q_PROPERTY(QString subColor        READ subColor        WRITE setSubColor        NOTIFY subStyleChanged)
    Q_PROPERTY(bool    subBold         READ subBold         WRITE setSubBold         NOTIFY subStyleChanged)
    Q_PROPERTY(double  subOutline      READ subOutline      WRITE setSubOutline      NOTIFY subStyleChanged)
    Q_PROPERTY(double  subShadow       READ subShadow       WRITE setSubShadow       NOTIFY subStyleChanged)
    Q_PROPERTY(int     subBackground   READ subBackground   WRITE setSubBackground   NOTIFY subStyleChanged)
    Q_PROPERTY(bool    subOverrideStyled READ subOverrideStyled WRITE setSubOverrideStyled NOTIFY subStyleChanged)
    Q_PROPERTY(int     subSecondSize   READ subSecondSize   WRITE setSubSecondSize   NOTIFY subStyleChanged)
    Q_PROPERTY(QString subSecondColor  READ subSecondColor  WRITE setSubSecondColor  NOTIFY subStyleChanged)
    Q_PROPERTY(bool    subSecondBlur   READ subSecondBlur   WRITE setSubSecondBlur   NOTIFY subSecondBlurChanged)
    Q_PROPERTY(QVariantMap picture     READ picture         WRITE setPicture         NOTIFY pictureChanged)
    Q_PROPERTY(bool    smoothMotion    READ smoothMotion    WRITE setSmoothMotion    NOTIFY pictureChanged)
    Q_PROPERTY(bool    preferDub       READ preferDub       WRITE setPreferDub       NOTIFY preferDubChanged)
    Q_PROPERTY(bool    aniskipEnabled  READ aniskipEnabled  WRITE setAniskipEnabled  NOTIFY aniskipEnabledChanged)
    Q_PROPERTY(bool    aniskipAuto     READ aniskipAuto     WRITE setAniskipAuto     NOTIFY aniskipAutoChanged)
    Q_PROPERTY(bool    normalizeAudio  READ normalizeAudio  WRITE setNormalizeAudio  NOTIFY normalizeAudioChanged)
    Q_PROPERTY(int     watchedPercent  READ watchedPercent  WRITE setWatchedPercent  NOTIFY watchedPercentChanged)
    Q_PROPERTY(int     seekShort       READ seekShort       WRITE setSeekShort       NOTIFY stepsChanged)
    Q_PROPERTY(int     seekLong        READ seekLong        WRITE setSeekLong        NOTIFY stepsChanged)
    Q_PROPERTY(int     afterEpisode    READ afterEpisode    WRITE setAfterEpisode    NOTIFY afterEpisodeChanged)
    // the player panel's background, in percent
    Q_PROPERTY(int     panelOpacity    READ panelOpacity    WRITE setPanelOpacity    NOTIFY panelOpacityChanged)
    // the danmaku and subtitle lists keep the current row in their middle
    Q_PROPERTY(bool    listsFollow     READ listsFollow     WRITE setListsFollow     NOTIFY listsFollowChanged)
    Q_PROPERTY(QString audioLanguage   READ audioLanguage   WRITE setAudioLanguage   NOTIFY trackLanguagesChanged)
    Q_PROPERTY(QString subtitleLanguage READ subtitleLanguage WRITE setSubtitleLanguage NOTIFY trackLanguagesChanged)
    Q_PROPERTY(QString secondSubtitleLanguage READ secondSubtitleLanguage WRITE setSecondSubtitleLanguage NOTIFY trackLanguagesChanged)
    Q_PROPERTY(int     subtitleMode    READ subtitleMode    WRITE setSubtitleMode    NOTIFY trackLanguagesChanged)
    Q_PROPERTY(bool    danmakuEnabled     READ danmakuEnabled     WRITE setDanmakuEnabled     NOTIFY danmakuEnabledChanged)
    Q_PROPERTY(int     danmakuOpacity     READ danmakuOpacity     WRITE setDanmakuOpacity     NOTIFY danmakuOpacityChanged)
    Q_PROPERTY(int     danmakuFontScale   READ danmakuFontScale   WRITE setDanmakuFontScale   NOTIFY danmakuFontScaleChanged)
    Q_PROPERTY(int     danmakuSpeed       READ danmakuSpeed       WRITE setDanmakuSpeed       NOTIFY danmakuSpeedChanged)
    Q_PROPERTY(int     danmakuArea        READ danmakuArea        WRITE setDanmakuArea        NOTIFY danmakuAreaChanged)
    Q_PROPERTY(int     danmakuAtOnce      READ danmakuAtOnce      WRITE setDanmakuAtOnce      NOTIFY danmakuAtOnceChanged)
    // the top of danmakuAtOnce's range, what the area holds at this size
    Q_PROPERTY(int     danmakuRoom        READ danmakuRoom                                    NOTIFY danmakuStyleChanged)
    // by DanmakuSite, whose 0 has none
    Q_PROPERTY(QList<int> danmakuLikes    READ danmakuLikes                                   NOTIFY danmakuLikesChanged)
    Q_PROPERTY(int     danmakuMinWeight   READ danmakuMinWeight   WRITE setDanmakuMinWeight   NOTIFY danmakuMinWeightChanged)
    Q_PROPERTY(bool    danmakuBold        READ danmakuBold        WRITE setDanmakuBold        NOTIFY danmakuBoldChanged)
    Q_PROPERTY(int     danmakuOutline     READ danmakuOutline     WRITE setDanmakuOutline     NOTIFY danmakuOutlineChanged)
    Q_PROPERTY(bool    danmakuBlockScroll READ danmakuBlockScroll WRITE setDanmakuBlockScroll NOTIFY danmakuBlockScrollChanged)
    Q_PROPERTY(bool    danmakuBlockTop    READ danmakuBlockTop    WRITE setDanmakuBlockTop    NOTIFY danmakuBlockTopChanged)
    Q_PROPERTY(bool    danmakuBlockBottom READ danmakuBlockBottom WRITE setDanmakuBlockBottom NOTIFY danmakuBlockBottomChanged)
    Q_PROPERTY(bool    danmakuBlockColour READ danmakuBlockColour WRITE setDanmakuBlockColour NOTIFY danmakuBlockColourChanged)
    Q_PROPERTY(bool    danmakuBlockRepeat READ danmakuBlockRepeat WRITE setDanmakuBlockRepeat NOTIFY danmakuBlockRepeatChanged)
    Q_PROPERTY(bool    danmakuBlockSpecial READ danmakuBlockSpecial WRITE setDanmakuBlockSpecial NOTIFY danmakuBlockSpecialChanged)
    Q_PROPERTY(bool    danmakuAvoidSubs   READ danmakuAvoidSubs   WRITE setDanmakuAvoidSubs   NOTIFY danmakuAvoidSubsChanged)
    Q_PROPERTY(QString danmakuBlockWords  READ danmakuBlockWords  WRITE setDanmakuBlockWords  NOTIFY danmakuBlockWordsChanged)
    Q_PROPERTY(QString danmakuFont        READ danmakuFont        WRITE setDanmakuFont        NOTIFY danmakuFontChanged)
    Q_PROPERTY(bool    discordEnabled  READ discordEnabled  WRITE setDiscordEnabled  NOTIFY discordEnabledChanged)
    Q_PROPERTY(bool    discordPrivate  READ discordPrivate  WRITE setDiscordPrivate  NOTIFY discordPrivateChanged)
    Q_PROPERTY(bool    updateCheck     READ updateCheck     WRITE setUpdateCheck     NOTIFY updateCheckChanged)
    Q_PROPERTY(bool    episodeNotifications READ episodeNotifications WRITE setEpisodeNotifications NOTIFY episodeNotificationsChanged)
    Q_PROPERTY(bool    bilibiliSync    READ bilibiliSync    WRITE setBilibiliSync    NOTIFY bilibiliSyncChanged)
    Q_PROPERTY(bool    trackerAutoPush READ trackerAutoPush WRITE setTrackerAutoPush NOTIFY trackerAutoPushChanged)
    Q_PROPERTY(QString themeName       READ themeName       WRITE setThemeName       NOTIFY themeNameChanged)
    Q_PROPERTY(QString daylight        READ daylight        WRITE setDaylight        NOTIFY daylightChanged)
    Q_PROPERTY(bool    visitors        READ visitors        WRITE setVisitors        NOTIFY visitorsChanged)
    Q_PROPERTY(bool    sounds          READ sounds          WRITE setSounds          NOTIFY soundsChanged)
    Q_PROPERTY(int     soundVolume     READ soundVolume     WRITE setSoundVolume     NOTIFY soundsChanged)
    Q_PROPERTY(double  uiScale         READ uiScale         WRITE setUiScale         NOTIFY uiScaleChanged)
    Q_PROPERTY(double  textScale       READ textScale       WRITE setTextScale       NOTIFY textScaleChanged)
    Q_PROPERTY(int     cardSize        READ cardSize        WRITE setCardSize        NOTIFY cardSizeChanged)
    Q_PROPERTY(bool    libraryRows     READ libraryRows     WRITE setLibraryRows     NOTIFY cardSizeChanged)
    Q_PROPERTY(bool    showExtras      READ showExtras      WRITE setShowExtras      NOTIFY showExtrasChanged)
    Q_PROPERTY(bool    continueStrip   READ continueStrip   WRITE setContinueStrip   NOTIFY continueStripChanged)
    Q_PROPERTY(bool    historyLines    READ historyLines    WRITE setHistoryLines    NOTIFY historyLinesChanged)
    Q_PROPERTY(bool    miniPlayer      READ miniPlayer      WRITE setMiniPlayer      NOTIFY miniPlayerChanged)
    Q_PROPERTY(int     miniCorner      READ miniCorner      WRITE setMiniCorner      NOTIFY miniPlayerChanged)
    Q_PROPERTY(int     miniWidth       READ miniWidth       WRITE setMiniWidth       NOTIFY miniPlayerChanged)
    Q_PROPERTY(bool    autoPip         READ autoPip         WRITE setAutoPip         NOTIFY miniPlayerChanged)
    Q_PROPERTY(QString appFont READ appFont WRITE setAppFont NOTIFY appFontChanged)
    Q_PROPERTY(bool simplifyChinese READ simplifyChinese WRITE setSimplifyChinese NOTIFY simplifyChineseChanged)
    Q_PROPERTY(int  windowWidth  READ windowWidth  WRITE setWindowWidth  NOTIFY windowSizeChanged)
    Q_PROPERTY(int  windowHeight READ windowHeight WRITE setWindowHeight NOTIFY windowSizeChanged)
    Q_PROPERTY(QStringList fontFamilies READ fontFamilies NOTIFY uiLanguageChanged)
    Q_PROPERTY(QString clockForm READ clockForm CONSTANT)
    Q_PROPERTY(QString uiLanguage READ uiLanguage WRITE setUiLanguage NOTIFY uiLanguageChanged)
    Q_PROPERTY(bool seekPreviewsEnabled READ seekPreviewsEnabled WRITE setSeekPreviewsEnabled NOTIFY seekPreviewsEnabledChanged)
    Q_PROPERTY(bool reduceMotion READ reduceMotion WRITE setReduceMotion NOTIFY reduceMotionChanged)
    Q_PROPERTY(QString subdlApiKey READ subdlApiKey WRITE setSubdlApiKey NOTIFY subtitleKeysChanged)
    Q_PROPERTY(QString jimakuApiKey READ jimakuApiKey WRITE setJimakuApiKey NOTIFY subtitleKeysChanged)
    Q_PROPERTY(QString subdlLanguages READ subdlLanguages WRITE setSubdlLanguages NOTIFY subdlLanguagesChanged)
    Q_PROPERTY(bool keepHistory    READ keepHistory    WRITE setKeepHistory    NOTIFY keepChanged)
    Q_PROPERTY(bool keepStatistics READ keepStatistics WRITE setKeepStatistics NOTIFY keepChanged)
    Q_PROPERTY(bool keepSearches   READ keepSearches   WRITE setKeepSearches   NOTIFY keepChanged)
    Q_PROPERTY(bool keepChoices    READ keepChoices    WRITE setKeepChoices    NOTIFY keepChanged)
    Q_PROPERTY(QString path            READ iniPath         CONSTANT)
    Q_PROPERTY(QString dataDir         READ dataDir         CONSTANT)

public:
    static Settings &instance();
    void syncFile();

    template <typename T>
    T get(const Config::Key<T> &key) const {
        return m_settings.value(QLatin1String(key.path), QVariant::fromValue(key.defaultValue)).template value<T>();
    }
    template <typename T>
    void set(const Config::Key<T> &key, const T &value) {
        m_settings.setValue(QLatin1String(key.path), QVariant::fromValue(value));
    }
    static bool lenientTls() { return s_lenientTls.load(std::memory_order_relaxed); }
    bool lenientTlsSetting() const { return get(Config::LenientTls); }
    void setLenientTls(bool v);

    static QString dataDir();
    static QString logDir();
    static QString iniPath();
    // the user's Pictures, or the app's own folder once Windows refuses that one
    static QString picturesDir();
    static void leavePictures() { s_ownPictures.store(true, std::memory_order_relaxed); }
    static QString toolPath(const QString &name);

    Q_INVOKABLE QVariant value(const QString &key, const QVariant &defaultValue = {}) const {
        return m_settings.value(key, defaultValue);
    }
    Q_INVOKABLE void setValue(const QString &key, const QVariant &value) {
        m_settings.setValue(key, value);
    }
    void remove(const QString &key) {
        m_settings.remove(key);
    }
    QMap<QString, QString> section(const Config::Section &path) const;
    void setSection(const Config::Section &path, const QMap<QString, QString> &values);

    QVariant choice(const QString &show, const QString &what) const;
    // an empty value drops it
    void setChoice(const QString &show, const QString &what, const QVariant &value);
    struct ShowChoices {
        QString key, link, title;
        qint64 changedAt = 0;
        QStringList kinds;
    };
    QList<ShowChoices> choices() const;
    QVariantMap takeChoices(const QStringList &keys);
    void restoreChoices(const QVariantMap &taken);
    // the old list's season and order stay behind; tracks is what Tracks becomes
    void moveChoices(const QString &from, const QString &to, const QString &tracks);
    static QString choiceKey(const QString &show) { return Config::linkKey("", show); }
    // names the show of a link, set by Application
    std::function<QString(const QString &link)> showTitle;

    // QSettings gives a one-entry list back as a string and an empty one as nothing
    Q_INVOKABLE QStringList history(const QString &key) const { return m_settings.value(key).toStringList(); }
    Q_INVOKABLE void prependToHistory(const QString &key, const QString &value, int maxCount = 10);
    Q_INVOKABLE void removeFromHistory(const QString &key, const QString &value);
    // restored entries go after those added since
    // what is gone of the list as it was before goes back to where it stood
    void restoreHistory(const QString &key, const QStringList &before, int maxCount = 10);

    // every setting but those that sign in somewhere or say what this PC did last
    QVariantMap copied() const;
    void takeCopied(const QVariantMap &values);
    Q_INVOKABLE QString blockPatternError(const QString &entry) const;

    bool keepHistory() const    { return get(Config::KeepHistory); }
    bool keepStatistics() const { return get(Config::KeepStatistics); }
    bool keepSearches() const   { return get(Config::KeepSearches); }
    bool keepChoices() const    { return get(Config::KeepChoices); }
    void setKeepHistory(bool v)    { apply(Config::KeepHistory, v, &Settings::keepChanged); }
    void setKeepStatistics(bool v) { apply(Config::KeepStatistics, v, &Settings::keepChanged); }
    void setKeepSearches(bool v)   { apply(Config::KeepSearches, v, &Settings::keepChanged); }
    void setKeepChoices(bool v)    { apply(Config::KeepChoices, v, &Settings::keepChanged); }

    int historyLimit() const    { return qMax(0, get(Config::HistoryLimit)); }
    bool mpvYtdlEnabled() const { return get(Config::Ytdl); }
    QString proxy() const       { return get(Config::Proxy); }
    bool proxyEnabled() const   { return get(Config::ProxyEnabled); }
    QString activeProxy() const { return proxyEnabled() ? proxy().trimmed() : QString(); }
    QString maxSpeed() const    { return get(Config::MaxSpeed); }
    int maxHeight() const { return s_maxHeight.load(std::memory_order_relaxed); }
    bool downloadDanmaku() const { return get(Config::DownloadDanmaku); }
    bool deleteWatched() const { return get(Config::DeleteWatched); }
    void setDeleteWatched(bool v) { apply(Config::DeleteWatched, v, &Settings::deleteWatchedChanged); }
    int subFontSize() const     { return get(Config::SubFontSize); }
    int subPos() const          { return get(Config::SubPos); }
    QString subFont() const     { return get(Config::SubFont); }
    QString subColor() const    { return get(Config::SubColor); }
    bool subBold() const        { return get(Config::SubBold); }
    double subOutline() const   { return get(Config::SubOutline); }
    double subShadow() const    { return get(Config::SubShadow); }
    int subBackground() const   { return get(Config::SubBackground); }
    bool subOverrideStyled() const { return get(Config::SubOverrideStyled); }
    int subSecondSize() const   { return qBound(40, get(Config::SubSecondSize), 100); }
    QString subSecondColor() const { return get(Config::SubSecondColor); }
    bool subSecondBlur() const  { return get(Config::SubSecondBlur); }
    void setSubFont(const QString &v) { apply(Config::SubFont, v, &Settings::subStyleChanged); }
    void setSubColor(const QString &v) { apply(Config::SubColor, v, &Settings::subStyleChanged); }
    void setSubBold(bool v)     { apply(Config::SubBold, v, &Settings::subStyleChanged); }
    void setSubOutline(double v) { apply(Config::SubOutline, qBound(0.0, v, 6.0), &Settings::subStyleChanged); }
    void setSubShadow(double v) { apply(Config::SubShadow, qBound(0.0, v, 6.0), &Settings::subStyleChanged); }
    void setSubBackground(int v) { apply(Config::SubBackground, qBound(0, v, 100), &Settings::subStyleChanged); }
    void setSubOverrideStyled(bool v) { apply(Config::SubOverrideStyled, v, &Settings::subStyleChanged); }
    void setSubSecondSize(int v) { apply(Config::SubSecondSize, qBound(40, v, 100), &Settings::subStyleChanged); }
    void setSubSecondColor(const QString &v) { apply(Config::SubSecondColor, v, &Settings::subStyleChanged); }
    void setSubSecondBlur(bool v) { apply(Config::SubSecondBlur, v, &Settings::subSecondBlurChanged); }
    bool smoothMotion() const   { return get(Config::SmoothMotion); }
    void setSmoothMotion(bool v) { apply(Config::SmoothMotion, v, &Settings::pictureChanged); }
    QVariantMap picture() const {
        return {{"brightness", get(Config::PictureBrightness)}, {"contrast", get(Config::PictureContrast)},
                {"saturation", get(Config::PictureSaturation)}, {"gamma", get(Config::PictureGamma)},
                {"deband", get(Config::PictureDeband)}, {"upscaler", get(Config::PictureUpscaler)},
                {"tooDark", get(Config::PictureTooDark)}};
    }
    void setPicture(const QVariantMap &values) {
        static constexpr std::pair<const char *, const Config::Key<int> *> kColours[] = {
            {"brightness", &Config::PictureBrightness}, {"contrast", &Config::PictureContrast},
            {"saturation", &Config::PictureSaturation}, {"gamma", &Config::PictureGamma}};
        static constexpr std::pair<const char *, const Config::Key<bool> *> kFixes[] = {
            {"deband", &Config::PictureDeband}, {"tooDark", &Config::PictureTooDark}};
        for (const auto &[name, key] : kColours)
            if (const QVariant value = values.value(QLatin1String(name)); value.isValid()) set(*key, qBound(-100, value.toInt(), 100));
        for (const auto &[name, key] : kFixes)
            if (const QVariant value = values.value(QLatin1String(name)); value.isValid()) set(*key, value.toBool());
        if (values.contains(QStringLiteral("upscaler")))
            set(Config::PictureUpscaler, values.value(QStringLiteral("upscaler")).toString());
        emit pictureChanged();
    }
    static QList<const char *> subStyleKeys() {
        return {Config::SubFont.path, Config::SubColor.path, Config::SubBold.path, Config::SubOutline.path,
                Config::SubShadow.path, Config::SubBackground.path, Config::SubOverrideStyled.path,
                Config::SubSecondSize.path, Config::SubSecondColor.path, Config::SubFontSize.path, Config::SubPos.path};
    }
    Q_INVOKABLE QVariantMap resetSubStyle() {
        QVariantMap before;
        for (const char *key : subStyleKeys()) {
            if (const QVariant saved = value(QLatin1String(key)); saved.isValid()) before.insert(QLatin1String(key), saved);
            remove(QLatin1String(key));
        }
        emit subStyleChanged();
        emit subFontSizeChanged();
        emit subPosChanged();
        return before;
    }
    Q_INVOKABLE void restoreSubStyle(const QVariantMap &before) {
        for (const char *key : subStyleKeys())
            if (before.contains(QLatin1String(key))) setValue(QLatin1String(key), before.value(QLatin1String(key)));
        emit subStyleChanged();
        emit subFontSizeChanged();
        emit subPosChanged();
    }
    bool aniskipEnabled() const { return get(Config::AniSkip); }
    bool aniskipAuto() const    { return get(Config::AniSkipAuto); }
    bool normalizeAudio() const { return get(Config::NormalizeAudio); }
    // a hand edit of settings.ini reads within the setter's range
    int watchedPercent() const  { return qBound(5, s_watchedPercent.load(std::memory_order_relaxed), 100); }
    int seekShort() const       { return qBound(1, get(Config::SeekShort), 600); }
    int seekLong() const        { return qBound(1, get(Config::SeekLong), 600); }
    void setSeekShort(int v)    { apply(Config::SeekShort, qBound(1, v, 600), &Settings::stepsChanged); }
    void setSeekLong(int v)     { apply(Config::SeekLong, qBound(1, v, 600), &Settings::stepsChanged); }
    int afterEpisode() const    { return qBound(0, get(Config::AfterEpisode), 2); }
    void setAfterEpisode(int v) { apply(Config::AfterEpisode, qBound(0, v, 2), &Settings::afterEpisodeChanged); }
    bool listsFollow() const    { return get(Config::ListsFollow); }
    void setListsFollow(bool v) { apply(Config::ListsFollow, v, &Settings::listsFollowChanged); }
    int panelOpacity() const    { return qBound(50, get(Config::PanelOpacity), 100); }
    void setPanelOpacity(int v) { apply(Config::PanelOpacity, qBound(50, v, 100), &Settings::panelOpacityChanged); }
    QString audioLanguage() const    { return get(Config::AudioLanguage); }
    QString subtitleLanguage() const { return get(Config::SubtitleLanguage); }
    QString secondSubtitleLanguage() const { return get(Config::SecondSubtitleLanguage); }
    int subtitleMode() const         { return qBound(0, get(Config::SubtitleMode), 2); }
    void setAudioLanguage(const QString &v)    { apply(Config::AudioLanguage, v, &Settings::trackLanguagesChanged); }
    void setSubtitleLanguage(const QString &v) {
        apply(Config::SubtitleLanguage, v, &Settings::trackLanguagesChanged);
        emit subdlLanguagesChanged();
    }
    void setSecondSubtitleLanguage(const QString &v) {
        apply(Config::SecondSubtitleLanguage, v, &Settings::trackLanguagesChanged);
        emit subdlLanguagesChanged();
    }
    void setSubtitleMode(int v)      { apply(Config::SubtitleMode, qBound(0, v, 2), &Settings::trackLanguagesChanged); }
    bool discordEnabled() const { return get(Config::DiscordEnabled); }
    bool discordPrivate() const { return get(Config::DiscordPrivate); }
    bool updateCheck() const { return get(Config::UpdateCheck); }
    bool episodeNotifications() const { return get(Config::EpisodeNotifications); }
    bool bilibiliSync() const   { return get(Config::BilibiliSync); }
    bool trackerAutoPush() const { return get(Config::TrackerAutoPush); }
    QString themeName() const   { return get(Config::ThemeName); }
    QString daylight() const    { return get(Config::Daylight); }
    bool visitors() const       { return get(Config::Visitors); }
    bool sounds() const         { return get(Config::Sounds); }
    int soundVolume() const     { return get(Config::SoundVolume); }
    double uiScale() const      { return get(Config::UiScale); }
    double textScale() const    { return get(Config::TextScale); }
    int cardSize() const        { return get(Config::CardSize); }
    void setCardSize(int v)     { apply(Config::CardSize, qBound(60, v, 200), &Settings::cardSizeChanged); }
    bool libraryRows() const    { return get(Config::LibraryRows); }
    void setLibraryRows(bool v) { apply(Config::LibraryRows, v, &Settings::cardSizeChanged); }
    bool showExtras() const     { return get(Config::ShowExtras); }
    void setShowExtras(bool v)  { apply(Config::ShowExtras, v, &Settings::showExtrasChanged); }
    bool continueStrip() const  { return get(Config::ContinueStrip); }
    void setContinueStrip(bool v) { apply(Config::ContinueStrip, v, &Settings::continueStripChanged); }
    bool historyLines() const   { return get(Config::HistoryLines); }
    void setHistoryLines(bool v) { apply(Config::HistoryLines, v, &Settings::historyLinesChanged); }
    bool miniPlayer() const     { return get(Config::MiniPlayer); }
    void setMiniPlayer(bool v)  { apply(Config::MiniPlayer, v, &Settings::miniPlayerChanged); }
    int miniCorner() const      { return get(Config::MiniCorner); }
    void setMiniCorner(int v)   { apply(Config::MiniCorner, qBound(0, v, 3), &Settings::miniPlayerChanged); }
    int miniWidth() const       { return get(Config::MiniWidth); }
    void setMiniWidth(int v)    { apply(Config::MiniWidth, qBound(200, v, 1600), &Settings::miniPlayerChanged); }
    bool autoPip() const        { return get(Config::AutoPip); }
    void setAutoPip(bool v)     { apply(Config::AutoPip, v, &Settings::miniPlayerChanged); }
    QString appFont() const { return get(Config::AppFont); }
    // on by default only where it leaves the app's own words alone, not in Japanese or Traditional
    bool simplifiesByDefault() const {
        const QString language = uiLanguage();
        return language == QLatin1String("en") || language == QLatin1String("zh_CN");
    }
    bool simplifyChinese() const { return value(QLatin1String(Config::SimplifyChinese.path), simplifiesByDefault()).toBool(); }
    void setSimplifyChinese(bool v) {
        if (simplifyChinese() == v) return;
        // a stored default would come along into the next language
        if (v == simplifiesByDefault()) remove(QLatin1String(Config::SimplifyChinese.path));
        else set(Config::SimplifyChinese, v);
        emit simplifyChineseChanged();
        emit settingsChanged();
    }
    QStringList fontFamilies() const;
    static QStringList uiLanguages() { return {"en", "zh_CN", "zh_TW", "ja", "ko"}; }
    QString uiLanguage() const {
        const QString value = get(Config::UiLanguage);
        return uiLanguages().contains(value) ? value : QStringLiteral("en");
    }
    static QString windowsLanguage() {
        const QLocale shown(QLocale::system().uiLanguages().value(0));
        switch (shown.language()) {
        case QLocale::Chinese: return shown.script() == QLocale::TraditionalHanScript ? "zh_TW" : "zh_CN";
        case QLocale::Japanese: return QStringLiteral("ja");
        case QLocale::Korean: return QStringLiteral("ko");
        default: return QStringLiteral("en");
        }
    }
    // clock times go by Windows' own setting, whatever language the app is in
    static QString clockForm() { return QLocale::system().timeFormat(QLocale::ShortFormat); }
    static QString clockText(const QTime &at) { return QLocale().toString(at, clockForm()); }
    static QString dayText(const QDate &day) { return QLocale().toString(day, QCoreApplication::translate("Ui", "d MMM yyyy")); }
    // the time alone where it is today's
    static QString momentText(const QDateTime &at) {
        return at.date() == QDate::currentDate() ? clockText(at.time()) : dayText(at.date()) + QLatin1Char(' ') + clockText(at.time());
    }
    bool seekPreviewsEnabled() const { return get(Config::SeekPreviews); }
    int  windowWidth() const  { return qMax(kMinWindowWidth,  get(Config::WindowWidth)); }
    int  windowHeight() const { return qMax(kMinWindowHeight, get(Config::WindowHeight)); }
    static constexpr int kMinWindowWidth  = 960;
    static constexpr int kMinWindowHeight = 600;
    bool reduceMotion() const { return get(Config::ReduceMotion); }
    QString downloadDir() const;

    bool preferDub() const      { return s_preferDub.load(std::memory_order_relaxed); }

    double watchedFraction() const { return watchedPercent() / 100.0; }

    QString subdlApiKey() const    { return get(Config::SubdlApiKey); }
    QString jimakuApiKey() const   { return get(Config::JimakuApiKey); }
    QString subdlLanguages() const;
    static QString subdlCodes(const QString &language);

    bool danmakuEnabled() const     { return get(Config::DanmakuEnabled); }
    int  danmakuOpacity() const     { return get(Config::DanmakuOpacity); }
    int  danmakuFontScale() const   { return get(Config::DanmakuFontScale); }
    int  danmakuSpeed() const       { return get(Config::DanmakuSpeed); }
    int  danmakuArea() const        { return get(Config::DanmakuArea); }
    int  danmakuAtOnce() const      { return get(Config::DanmakuAtOnce); }
    int  danmakuRoom() const;
    QList<int> danmakuLikes() const {
        QList<int> likes{0};
        for (const auto &key : Config::DanmakuLikes) likes << get(key);
        return likes;
    }
    int  danmakuMinWeight() const   { return get(Config::DanmakuMinWeight); }
    bool danmakuBold() const        { return get(Config::DanmakuBold); }
    int  danmakuOutline() const     { return get(Config::DanmakuOutline); }
    bool danmakuBlockScroll() const { return get(Config::DanmakuBlockScroll); }
    bool danmakuBlockTop() const    { return get(Config::DanmakuBlockTop); }
    bool danmakuBlockBottom() const { return get(Config::DanmakuBlockBottom); }
    bool danmakuBlockColour() const { return get(Config::DanmakuBlockColour); }
    bool danmakuBlockRepeat() const { return get(Config::DanmakuBlockRepeat); }
    bool danmakuBlockSpecial() const { return get(Config::DanmakuBlockSpecial); }
    bool danmakuAvoidSubs() const   { return get(Config::DanmakuAvoidSubs); }
    QString danmakuBlockWords() const { return get(Config::DanmakuBlockWords); }
    QString danmakuFont() const     { return get(Config::DanmakuFont); }
    // kind is speed, area, likes or level
    Q_INVOKABLE static QList<int> danmakuSteps(const QString &kind);

    void setHistoryLimit(int v)    { apply(Config::HistoryLimit, qMax(0, v), &Settings::historyLimitChanged); }
    void setMpvYtdlEnabled(bool v) { apply(Config::Ytdl, v, &Settings::mpvYtdlEnabledChanged); }
    void setMaxHeight(int v) {
        if (apply(Config::MaxHeight, v, &Settings::maxHeightChanged))
            s_maxHeight.store(get(Config::MaxHeight), std::memory_order_relaxed);
    }
    void setDownloadDanmaku(bool v) { apply(Config::DownloadDanmaku, v, &Settings::downloadDanmakuChanged); }
    Q_INVOKABLE bool commitMaxSpeed(const QString &text);
    Q_INVOKABLE bool commitDownloadDir(const QString &dir);
    void setAppFont(const QString &v);
    void setUiLanguage(const QString &v);
    void setSeekPreviewsEnabled(bool v) { apply(Config::SeekPreviews, v, &Settings::seekPreviewsEnabledChanged); }
    void setWindowWidth(int v)  { apply(Config::WindowWidth,  qMax(kMinWindowWidth,  v), &Settings::windowSizeChanged); }
    void setWindowHeight(int v) { apply(Config::WindowHeight, qMax(kMinWindowHeight, v), &Settings::windowSizeChanged); }
    void setReduceMotion(bool v) { apply(Config::ReduceMotion, v, &Settings::reduceMotionChanged); }
    void setSubdlApiKey(const QString &v) { apply(Config::SubdlApiKey, v.trimmed(), &Settings::subtitleKeysChanged); }
    void setJimakuApiKey(const QString &v) { apply(Config::JimakuApiKey, v.trimmed(), &Settings::subtitleKeysChanged); }
    void setSubdlLanguages(const QString &v);
    void setSubPos(int v)          { apply(Config::SubPos, v, &Settings::subPosChanged); }
    void setAniskipEnabled(bool v) { apply(Config::AniSkip, v, &Settings::aniskipEnabledChanged); }
    void setAniskipAuto(bool v)    { apply(Config::AniSkipAuto, v, &Settings::aniskipAutoChanged); }
    void setNormalizeAudio(bool v) { apply(Config::NormalizeAudio, v, &Settings::normalizeAudioChanged); }
    void setWatchedPercent(int v) {
        if (apply(Config::WatchedPercent, qBound(5, v, 100), &Settings::watchedPercentChanged))
            s_watchedPercent.store(get(Config::WatchedPercent), std::memory_order_relaxed);
    }
    void setDiscordEnabled(bool v) { apply(Config::DiscordEnabled, v, &Settings::discordEnabledChanged); }
    void setDiscordPrivate(bool v) { apply(Config::DiscordPrivate, v, &Settings::discordPrivateChanged); }
    void setUpdateCheck(bool v) { apply(Config::UpdateCheck, v, &Settings::updateCheckChanged); }
    void setEpisodeNotifications(bool v) { apply(Config::EpisodeNotifications, v, &Settings::episodeNotificationsChanged); }
    void setBilibiliSync(bool v)   { apply(Config::BilibiliSync, v, &Settings::bilibiliSyncChanged); }
    void setTrackerAutoPush(bool v) { apply(Config::TrackerAutoPush, v, &Settings::trackerAutoPushChanged); }
    void setThemeName(const QString &v)   { apply(Config::ThemeName, v, &Settings::themeNameChanged); }
    void setDaylight(const QString &v)    { apply(Config::Daylight, v, &Settings::daylightChanged); }
    void setVisitors(bool v)              { apply(Config::Visitors, v, &Settings::visitorsChanged); }
    void setSounds(bool v)                { apply(Config::Sounds, v, &Settings::soundsChanged); }
    void setSoundVolume(int v)            { apply(Config::SoundVolume, qBound(0, v, 100), &Settings::soundsChanged); }
    QString chinaRelay() const { return get(Config::ChinaRelay); }
    void setChinaRelay(const QString &v);
    void setProxy(const QString &v);
    void setProxyEnabled(bool v);
    void setDownloadDir(const QString &dir);
    void setUiScale(double v);
    void setTextScale(double v);
    void setPreferDub(bool v);

    void setSubFontSize(int v)        { apply(Config::SubFontSize, v, &Settings::subFontSizeChanged); }
    void setDanmakuOpacity(int v)     { applyDanmakuStyle(Config::DanmakuOpacity, qBound(10, v, 100), &Settings::danmakuOpacityChanged); }
    void setDanmakuFontScale(int v)   { applyDanmakuStyle(Config::DanmakuFontScale, qBound(50, v, 200), &Settings::danmakuFontScaleChanged); }
    void setDanmakuSpeed(int v)       { applyDanmakuStyle(Config::DanmakuSpeed, qBound(25, v, 400), &Settings::danmakuSpeedChanged); }
    void setDanmakuArea(int v)        { applyDanmakuStyle(Config::DanmakuArea, qBound(10, v, 100), &Settings::danmakuAreaChanged); }
    void setDanmakuAtOnce(int v)      { applyDanmakuStyle(Config::DanmakuAtOnce, qMax(0, v), &Settings::danmakuAtOnceChanged); }
    Q_INVOKABLE void setDanmakuLikes(int site, int v) {
        if (site > 0 && site <= int(std::size(Config::DanmakuLikes)))
            applyDanmakuStyle(Config::DanmakuLikes[site - 1], qMax(0, v), &Settings::danmakuLikesChanged);
    }
    void setDanmakuMinWeight(int v)   { applyDanmakuStyle(Config::DanmakuMinWeight, qBound(0, v, 11), &Settings::danmakuMinWeightChanged); }
    void setDanmakuBold(bool v)       { applyDanmakuStyle(Config::DanmakuBold, v, &Settings::danmakuBoldChanged); }
    void setDanmakuOutline(int v)     { applyDanmakuStyle(Config::DanmakuOutline, qBound(0, v, 2), &Settings::danmakuOutlineChanged); }
    void setDanmakuBlockScroll(bool v){ applyDanmakuStyle(Config::DanmakuBlockScroll, v, &Settings::danmakuBlockScrollChanged); }
    void setDanmakuBlockTop(bool v)   { applyDanmakuStyle(Config::DanmakuBlockTop, v, &Settings::danmakuBlockTopChanged); }
    void setDanmakuBlockBottom(bool v){ applyDanmakuStyle(Config::DanmakuBlockBottom, v, &Settings::danmakuBlockBottomChanged); }
    void setDanmakuBlockColour(bool v){ applyDanmakuStyle(Config::DanmakuBlockColour, v, &Settings::danmakuBlockColourChanged); }
    void setDanmakuBlockRepeat(bool v){ applyDanmakuStyle(Config::DanmakuBlockRepeat, v, &Settings::danmakuBlockRepeatChanged); }
    void setDanmakuBlockSpecial(bool v) { applyDanmakuStyle(Config::DanmakuBlockSpecial, v, &Settings::danmakuBlockSpecialChanged); }
    void setDanmakuAvoidSubs(bool v)  { applyDanmakuStyle(Config::DanmakuAvoidSubs, v, &Settings::danmakuAvoidSubsChanged); }
    void setDanmakuBlockWords(const QString &v) { applyDanmakuStyle(Config::DanmakuBlockWords, v, &Settings::danmakuBlockWordsChanged); }
    void setDanmakuFont(const QString &v) {
        applyDanmakuStyle(Config::DanmakuFont, v.isEmpty() ? Config::DanmakuFont.defaultValue : v, &Settings::danmakuFontChanged);
    }

    void setDanmakuEnabled(bool v) {
        if (get(Config::DanmakuEnabled) == v) return;
        set(Config::DanmakuEnabled, v);
        syncDanmakuOptions();
        emit danmakuEnabledChanged();
        emit settingsChanged();
    }

    // returns the old values for Undo; Show danmaku, block words and the download choice stay
    Q_INVOKABLE QVariantMap resetDanmakuAppearance();
    Q_INVOKABLE void restoreDanmakuAppearance(const QVariantMap &before);

    static QString tempDir();

signals:
    void keepChanged();
    // the choices of a show, or the searches, that Your data lists
    void storedChanged();
    void historyLimitChanged();
    void mpvYtdlEnabledChanged();
    void proxyChanged();
    void chinaRelayChanged();
    void lenientTlsChanged();
    void proxyEnabledChanged();
    void downloadDirChanged();
    void maxSpeedChanged();
    void maxHeightChanged();
    void downloadDanmakuChanged();
    void deleteWatchedChanged();
    void subFontSizeChanged();
    void subPosChanged();
    void subStyleChanged();
    void subSecondBlurChanged();
    void pictureChanged();
    void preferDubChanged();
    void aniskipEnabledChanged();
    void aniskipAutoChanged();
    void normalizeAudioChanged();
    void watchedPercentChanged();
    void stepsChanged();
    void panelOpacityChanged();
    void listsFollowChanged();
    void afterEpisodeChanged();
    void trackLanguagesChanged();
    void danmakuEnabledChanged();
    void danmakuOpacityChanged();
    void danmakuFontScaleChanged();
    void danmakuSpeedChanged();
    void danmakuAreaChanged();
    void danmakuAtOnceChanged();
    void danmakuLikesChanged();
    void danmakuMinWeightChanged();
    void danmakuBoldChanged();
    void danmakuOutlineChanged();
    void danmakuBlockScrollChanged();
    void danmakuBlockTopChanged();
    void danmakuBlockBottomChanged();
    void danmakuBlockColourChanged();
    void danmakuBlockRepeatChanged();
    void danmakuBlockSpecialChanged();
    void danmakuAvoidSubsChanged();
    void danmakuBlockWordsChanged();
    void danmakuFontChanged();
    void discordEnabledChanged();
    void discordPrivateChanged();
    void updateCheckChanged();
    void episodeNotificationsChanged();
    void bilibiliSyncChanged();
    void trackerAutoPushChanged();
    void themeNameChanged();
    void daylightChanged();
    void visitorsChanged();
    void soundsChanged();
    void uiScaleChanged();
    void textScaleChanged();
    void cardSizeChanged();
    void showExtrasChanged();
    void continueStripChanged();
    void historyLinesChanged();
    void miniPlayerChanged();
    void appFontChanged();
    void simplifyChineseChanged();
    void uiLanguageChanged();
    void seekPreviewsEnabledChanged();
    void windowSizeChanged();
    void reduceMotionChanged();
    void subtitleKeysChanged();
    void subdlLanguagesChanged();

    void danmakuStyleChanged();
    void settingsChanged();

private:
    template <typename T, typename Signal>
    bool apply(const Config::Key<T> &key, const T &value, Signal changed) {
        if (get(key) == value) return false;
        set(key, value);
        emit (this->*changed)();
        emit settingsChanged();
        return true;
    }

    template <typename T, typename Signal>
    void applyDanmakuStyle(const Config::Key<T> &key, const T &value, Signal changed) {
        if (!apply(key, value, changed)) return;
        syncDanmakuOptions();
        emit danmakuStyleChanged();
    }

    void mirror();
    void syncDanmakuOptions() const;
    QVariantList shownNow() const;
    void announce(const QVariantList &shown);
    void applyProxySettings(const QString &proxyString);
    bool eventFilter(QObject *object, QEvent *event) override;

    Settings();

    void tidyChoices(const QString &key);

    mutable QSettings m_settings;
    // picks made while they are not kept, which hold until AoWave closes
    QVariantMap m_unkept;
    // the font pickers read the list once a row, and the system's fonts are fixed for a session
    mutable QHash<QString, QStringList> m_fontFamilies;
    inline static std::atomic<bool> s_lenientTls{true};
    inline static std::atomic<bool> s_ownPictures{false};
    QFileSystemWatcher m_fileWatcher;
    QTimer m_reloadTimer;
    // size and time as the last sync left the file, to tell another writer's edit
    std::pair<qint64, qint64> m_fileStamp;
    // what workers read, since one QSettings is not safe across threads
    static inline std::atomic<bool> s_preferDub{false};
    static inline std::atomic<int>  s_watchedPercent{Config::WatchedPercent.defaultValue};
    static inline std::atomic<int>  s_maxHeight{Config::MaxHeight.defaultValue};
};

DECLARE_QML_SINGLETON(Settings);
