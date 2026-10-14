#include "app/logger.h"
#include "app/settings.h"
#include "system/platform.h"
#include <QCoreApplication>
#include <QDateTime>
#include <QDesktopServices>
#include <QFile>
#include <QMap>
#include <QMutex>
#include <QRegularExpression>
#include <QScopedValueRollback>
#include <QUrl>
#include <algorithm>
#include <chrono>
#include <utility>
#include <vector>

void LogListModel::append(qint64 msecs, int level, const QString &area, const QString &message) {
    // a warning raised while a view handles this model's signal would change the model mid-signal
    if (m_changing) {
        QMetaObject::invokeMethod(this, [this, msecs, level, area, message] { append(msecs, level, area, message); },
                                  Qt::QueuedConnection);
        return;
    }
    const QScopedValueRollback changing(m_changing, true);
    if (level == Error) setErrorsUnseen(true);
    if (!m_entries.isEmpty()) {
        Entry &last = m_entries.last();
        if (last.level == level && last.area == area && last.message == message) {
            ++last.repeats;
            last.msecs = msecs;
            const QModelIndex at = index(int(m_entries.size()) - 1);
            emit dataChanged(at, at, {TimeRole, StampRole, RepeatsRole});
            return;
        }
    }
    if (m_entries.size() >= kMaxEntries) {
        beginRemoveRows({}, 0, 0);
        m_entries.removeFirst();
        endRemoveRows();
    }
    beginInsertRows({}, int(m_entries.size()), int(m_entries.size()));
    m_entries.append({msecs, level, area, message, 1});
    endInsertRows();
}

void LogListModel::clear() {
    const QScopedValueRollback changing(m_changing, true);
    beginResetModel();
    m_entries.clear();
    endResetModel();
    setErrorsUnseen(false);
}

int LogListModel::hold() {
    if (m_entries.isEmpty()) return 0;
    const int handle = ++m_lastHandle;
    const QScopedValueRollback changing(m_changing, true);
    beginResetModel();
    m_held.insert(handle, std::exchange(m_entries, {}));
    endResetModel();
    setErrorsUnseen(false);
    return handle;
}

void LogListModel::restoreHeld(int handle) {
    if (!m_held.contains(handle)) return;
    QList<Entry> back = m_held.take(handle);
    const QScopedValueRollback changing(m_changing, true);
    beginResetModel();
    back += m_entries;
    m_entries = back.size() > kMaxEntries ? back.last(kMaxEntries) : back;
    endResetModel();
}

void LogListModel::settleHeld(int handle) { m_held.remove(handle); }

void LogListModel::openFolder() const { QDesktopServices::openUrl(QUrl::fromLocalFile(Settings::logDir())); }

void LogListModel::markSeen() { setErrorsUnseen(false); }

void LogListModel::setErrorsUnseen(bool unseen) {
    if (m_errorsUnseen == unseen) return;
    m_errorsUnseen = unseen;
    emit errorsUnseenChanged();
}

int LogListModel::rowCount(const QModelIndex &parent) const {
    return parent.isValid() ? 0 : int(m_entries.size());
}

QVariant LogListModel::data(const QModelIndex &index, int role) const {
    if (index.row() < 0 || index.row() >= m_entries.size()) return {};
    const Entry &entry = m_entries.at(index.row());
    switch (role) {
    case TimeRole:    return QDateTime::fromMSecsSinceEpoch(entry.msecs).toString(QStringLiteral("hh:mm:ss"));
    case StampRole:   return Log::stampOf(entry.msecs);
    case AreaRole:    return entry.area;
    case MessageRole: return entry.message;
    case LevelRole:   return entry.level;
    case RepeatsRole: return entry.repeats;
    default:          return {};
    }
}

QHash<int, QByteArray> LogListModel::roleNames() const {
    return {{TimeRole, "time"}, {StampRole, "stamp"}, {AreaRole, "area"}, {MessageRole, "message"},
            {LevelRole, "level"}, {RepeatsRole, "repeats"}};
}

LogFilterModel::LogFilterModel(QObject *parent) : QSortFilterProxyModel(parent) {
    for (auto signal : {&QAbstractItemModel::rowsInserted, &QAbstractItemModel::rowsRemoved})
        connect(this, signal, this, &LogFilterModel::countChanged);
    connect(this, &QAbstractItemModel::modelReset, this, &LogFilterModel::countChanged);
    m_recount.setSingleShot(true);
    m_recount.setInterval(200);
    connect(&m_recount, &QTimer::timeout, this, [this] { emit countsChanged(); });
}

void LogFilterModel::setSourceModel(QAbstractItemModel *source) {
    QSortFilterProxyModel::setSourceModel(source);
    if (!source) return;
    // a stream of lines signals at most once an interval
    const auto later = [this] {
        m_countsDirty = true;
        if (!m_recount.isActive()) m_recount.start();
    };
    connect(source, &QAbstractItemModel::rowsInserted, this, later);
    connect(source, &QAbstractItemModel::rowsRemoved, this, later);
    connect(source, &QAbstractItemModel::dataChanged, this, later);
    connect(source, &QAbstractItemModel::modelReset, this, &LogFilterModel::countsChangedNow);
    countsChangedNow();
}

template <typename T, typename U>
void LogFilterModel::applyFilter(T &field, const U &value) {
    if (field == T(value)) return;
    beginFilterChange();
    field = T(value);
    emit filtersChanged();
    endFilterChange(QSortFilterProxyModel::Direction::Rows);
    countsChangedNow();
}

void LogFilterModel::setMinLevel(int level)            { applyFilter(m_minLevel, qBound(0, level, int(LogListModel::Error))); }
void LogFilterModel::setAreas(const QStringList &areas) { applyFilter(m_areas, areas); }
void LogFilterModel::setHiddenAreas(const QStringList &areas) { applyFilter(m_hiddenAreas, areas); }
void LogFilterModel::setSearch(const QString &text)     { applyFilter(m_search, text.trimmed()); }

bool LogFilterModel::found(const QModelIndex &entry) const {
    return m_search.isEmpty() || entry.data(LogListModel::MessageRole).toString().contains(m_search, Qt::CaseInsensitive)
           || entry.data(LogListModel::AreaRole).toString().contains(m_search, Qt::CaseInsensitive);
}

bool LogFilterModel::areaShown(const QString &area) const {
    return (m_areas.isEmpty() || m_areas.contains(area)) && !m_hiddenAreas.contains(area);
}

bool LogFilterModel::filterAcceptsRow(int row, const QModelIndex &parent) const {
    const QModelIndex entry = sourceModel()->index(row, 0, parent);
    return entry.data(LogListModel::LevelRole).toInt() >= m_minLevel
           && areaShown(entry.data(LogListModel::AreaRole).toString()) && found(entry);
}

void LogFilterModel::countsChangedNow() {
    m_countsDirty = true;
    m_recount.stop();
    emit countsChanged();
}

void LogFilterModel::countNow() const {
    if (!m_countsDirty) return;
    m_countsDirty = false;
    const QAbstractItemModel *source = sourceModel();
    QList<int> levels(LogListModel::Error + 1, 0);
    QMap<QString, int> areas;
    const int rows = source ? source->rowCount() : 0;
    for (int row = 0; row < rows; ++row) {
        const QModelIndex entry = source->index(row, 0);
        const QString area = entry.data(LogListModel::AreaRole).toString();
        int &inArea = areas[area];
        if (!found(entry)) continue;
        const int level = qBound(0, entry.data(LogListModel::LevelRole).toInt(), int(LogListModel::Error));
        if (areaShown(area)) ++levels[level];
        if (level >= m_minLevel) ++inArea;
    }
    m_total = rows;
    m_levelCounts.clear();
    for (const int count : levels) m_levelCounts << count;
    m_areaCounts.clear();
    for (auto it = areas.cbegin(); it != areas.cend(); ++it)
        m_areaCounts << QVariantMap{{QStringLiteral("area"), it.key()}, {QStringLiteral("count"), it.value()}};
}

QString LogFilterModel::text(const QVariantList &rows) const {
    QList<int> wanted;
    if (rows.isEmpty())
        for (int row = 0; row < rowCount(); ++row) wanted << row;
    else
        for (const QVariant &row : rows) wanted << row.toInt();
    std::sort(wanted.begin(), wanted.end());
    QStringList lines;
    for (const int row : wanted) {
        const QModelIndex at = index(row, 0);
        if (!at.isValid()) continue;
        QString line = Log::lineOf(at.data(LogListModel::StampRole).toString(), at.data(LogListModel::LevelRole).toInt(),
                                   at.data(LogListModel::AreaRole).toString(), at.data(LogListModel::MessageRole).toString());
        if (const int times = at.data(LogListModel::RepeatsRole).toInt(); times > 1)
            line += QStringLiteral(" (×%1)").arg(times);
        lines << line;
    }
    return lines.join(QLatin1Char('\n'));
}

QVariantMap LogFilterModel::entry(int row) const {
    const QModelIndex at = index(row, 0);
    return {{QStringLiteral("area"), at.data(LogListModel::AreaRole).toString()},
            {QStringLiteral("message"), at.data(LogListModel::MessageRole).toString()},
            {QStringLiteral("level"), at.data(LogListModel::LevelRole).toInt()}};
}

LogListModel Log::logListModel{};

namespace {

constexpr int kLabelWidth     = 14;
constexpr int kMaxWaiting     = 2000;
constexpr qint64 kMaxLogBytes = 64 * 1024 * 1024;

QtMessageHandler s_previousHandler = nullptr;
thread_local qint64 t_lastProblemMs = -1;

qint64 steadyMs() {
    return std::chrono::duration_cast<std::chrono::milliseconds>(std::chrono::steady_clock::now().time_since_epoch()).count();
}

// all guarded by fileMutex
QMutex &fileMutex() { static QMutex mutex; return mutex; }
QFile  &logFile()   { static QFile file; return file; }
QStringList &waitingLines() { static QStringList lines; return lines; }
bool s_fileAllowed = false;
bool s_fileFailed = false;
bool s_fileRotated = true;

void writeLocked(const QString &line) {
    if (!s_fileAllowed) {
        if (waitingLines().size() < kMaxWaiting) waitingLines() << line;
        return;
    }
    QFile &file = logFile();
    if (!file.isOpen()) {
        if (s_fileFailed) return;
        const QString path = Settings::logDir() + QLatin1Char('/') + QCoreApplication::applicationName() + QStringLiteral(".log");
        // a failed open would rotate the files again on every line
        s_fileFailed = !Log::openLogFile(file, path, &s_fileRotated);
        if (s_fileFailed) return;
    }
    file.write(line.toUtf8() + '\n');
    // a long session rolls over as a restart does, unless another program holds the file
    if (s_fileRotated && file.pos() > kMaxLogBytes) file.close();
}

void writeLine(const QString &line) {
    QMutexLocker lock(&fileMutex());
    writeLocked(line);
}

QString centred(const QString &text, int width) {
    const int left = qMax(0, (width - int(text.size())) / 2);
    const int right = qMax(0, width - left - int(text.size()));
    return QString(left, ' ') + text + QString(right, ' ');
}

// Log writes via qDebug: pass debug and info on or every line loops back
void onQtMessage(QtMsgType type, const QMessageLogContext &context, const QString &message) {
    if (type == QtWarningMsg && Log::isClipboardRetry(context, message)) return;
    const bool page = Log::isPageConsole(context);
    if (page && type != QtCriticalMsg && type != QtFatalMsg) return;
    if (s_previousHandler) s_previousHandler(type, context, message);
    if (page || type == QtDebugMsg || type == QtInfoMsg || !QCoreApplication::instance()) return;
    const QByteArrayView category(context.category ? context.category : "");
    // QML's own and the default category say nothing a reader needs
    const bool named = !category.isEmpty() && category != "default" && category != "qml";
    Log(type == QtWarningMsg ? LogListModel::Warning : LogListModel::Error)
        << "Qt" << (named ? QString::fromLatin1(category) + QStringLiteral(": ") + message : message);
}

}

Log::Log(Level level)
    : m_debug(qDebug().noquote().nospace())
    , m_level(level)
    , m_msecs(QDateTime::currentMSecsSinceEpoch())
{
    static constexpr int kColours[] = {90, 36, 33, 31};
    m_debug << QStringLiteral("\033[%1m[").arg(kColours[qBound(0, int(level), int(LogListModel::Error))]);
}

Log::~Log() {
    m_debug << " \033[0m";
    const QString message = m_fields.join(QLatin1Char(' '));
    // what a dialog or toast said is not the cause of the next one
    if (m_level >= LogListModel::Warning && m_area != QLatin1String("Shown")) t_lastProblemMs = steadyMs();
    QMetaObject::invokeMethod(&logListModel, [msecs = m_msecs, level = int(m_level), area = m_area, message] {
        logListModel.append(msecs, level, area, message);
    });
    writeLine(lineOf(stampOf(m_msecs), m_level, m_area, message));
}

void Log::add(const QString &text) {
    const QString str = oneLine(maskSecrets(text));
    if (!m_haveArea) {
        m_haveArea = true;
        m_area = str;
        m_debug << centred(str, kLabelWidth) << "]";
    } else {
        m_fields << str;
        m_debug << " " << str;
    }
}

QString Log::stampOf(qint64 msecs) {
    return QDateTime::fromMSecsSinceEpoch(msecs).toString(QStringLiteral("yyyy-MM-dd hh:mm:ss.zzz"));
}

QString Log::lineOf(const QString &stamp, int level, const QString &area, const QString &message) {
    static constexpr char kLetters[] = "DIWE";
    QString line = stamp + QLatin1Char(' ') + QLatin1Char(kLetters[qBound(0, level, int(LogListModel::Error))]);
    if (!area.isEmpty()) line += QLatin1Char(' ') + area;
    if (!message.isEmpty()) line += QLatin1Char(' ') + message;
    return line;
}

bool Log::openLogFile(QFile &file, const QString &path, bool *rotated) {
    // the newest moves aside first: shifting the older ones for a file that cannot move would lose one
    const QString moving = path + QStringLiteral(".rotating");
    const bool moved = !QFile::exists(path) || Platform::replaceFile(path, moving);
    if (moved && QFile::exists(moving)) {
        for (int i = kKeptFiles - 1; i > 1; --i)
            if (const QString older = path + QLatin1Char('.') + QString::number(i - 1); QFile::exists(older))
                Platform::replaceFile(older, path + QLatin1Char('.') + QString::number(i));
        Platform::replaceFile(moving, path + QStringLiteral(".1"));
    }
    if (rotated) *rotated = moved;
    file.setFileName(path);
    // emptying a log another program still writes would lose its lines
    return file.open(QIODevice::WriteOnly | QIODevice::Text | QIODevice::Unbuffered
                     | (moved ? QIODevice::Truncate : QIODevice::Append));
}

void Log::openFile() {
    QMutexLocker lock(&fileMutex());
    s_fileAllowed = true;
    for (const QString &line : std::exchange(waitingLines(), {})) writeLocked(line);
}

bool Log::problemLoggedWithin(int ms) {
    return t_lastProblemMs >= 0 && steadyMs() - t_lastProblemMs <= ms;
}

namespace {

struct StartupMark { QString phase; qint64 ms; };
QMutex &markMutex() { static QMutex mutex; return mutex; }
std::vector<StartupMark> &waitingMarks() { static std::vector<StartupMark> marks; return marks; }
bool s_traceEnded = false;

}

void Log::mark(const char *phase) {
    const qint64 ms = Platform::msSinceProcessStart();
    QMutexLocker lock(&markMutex());
    if (s_traceEnded) return;
    waitingMarks().push_back({QString::fromLatin1(phase), ms});
    if (!QCoreApplication::instance()) return;
    s_traceEnded = qstrcmp(phase, "settled") == 0;
    const std::vector<StartupMark> due = std::exchange(waitingMarks(), {});
    lock.unlock();
    for (const StartupMark &entry : due) logDebug() << "Startup" << entry.phase << entry.ms << "ms";
}

void Log::forwardQtMessages() { s_previousHandler = qInstallMessageHandler(onQtMessage); }

bool Log::isClipboardRetry(const QMessageLogContext &context, const QString &message) {
    return context.category && qstrcmp(context.category, "qt.qpa.mime") == 0
           && message.startsWith(QLatin1String("Retrying to obtain clipboard"));
}

bool Log::isPageConsole(const QMessageLogContext &context) {
    return context.category && qstrcmp(context.category, "js") == 0;
}

QString Log::maskSecrets(QString text) {
    // whole names only: "design" must not read as "sign"
    static const QString names = QStringLiteral(
        "api[_-]?key|access[_-]?key|access[_-]?token|refresh[_-]?token|id[_-]?token|x[_-]?token|auth[_-]?token|token|"
        "auth|auth[_-]?key|sign|signature|sig|upsig|verify|vrf|secret|client[_-]?secret|session|session[_-]?id|"
        "sessdata|bili_jct|csrf|csrf[_-]?token|password|passwd|autologin|autologinkey|cookie|key");
    static const QRegularExpression header(
        QStringLiteral("((?:^|\\s)(?:Cookie|Set-Cookie|Authorization|Proxy-Authorization|X-Api-Key)\\s*:\\s*)\\S[^\\r\\n]*"),
        QRegularExpression::CaseInsensitiveOption);
    static const QRegularExpression pair(QStringLiteral("((?:^|[?#&;,\\s])(?:%1)=)[^&;,\\s\"']+").arg(names),
                                         QRegularExpression::CaseInsensitiveOption);
    static const QRegularExpression json(QStringLiteral("(\"(?:%1)\"\\s*:\\s*\")[^\"]*").arg(names),
                                         QRegularExpression::CaseInsensitiveOption);
    static const QRegularExpression bearer(QStringLiteral("(Bearer\\s+)[A-Za-z0-9._~+/=-]+"), QRegularExpression::CaseInsensitiveOption);
    const QString masked = QStringLiteral("\\1***");
    return text.replace(header, masked).replace(pair, masked).replace(json, masked).replace(bearer, masked);
}

QString Log::oneLine(const QString &text) {
    for (QChar c : text)
        if (c == u'\n' || c == u'\r' || c == QChar::LineSeparator || c == QChar::ParagraphSeparator)
            return text.simplified();
    return text;
}
