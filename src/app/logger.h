#pragma once
#include <QAbstractListModel>
#include <QByteArray>
#include <QDebug>
#include <QHash>
#include <QSortFilterProxyModel>
#include <QString>
#include <QStringList>
#include <QTimer>
#include <QVariantList>
#include <QVariantMap>
#include <qqmlintegration.h>
#include <string>

class QFile;

class LogListModel : public QAbstractListModel {
    Q_OBJECT
    QML_ANONYMOUS
    Q_PROPERTY(bool errorsUnseen READ errorsUnseen NOTIFY errorsUnseenChanged)
public:
    // QML compares levels as these numbers
    enum Level { Debug, Info, Warning, Error };
    Q_ENUM(Level)
    enum Role { TimeRole = Qt::UserRole, StampRole, AreaRole, MessageRole, LevelRole, RepeatsRole };

    explicit LogListModel(QObject *parent = nullptr) : QAbstractListModel(parent) {}

    static constexpr int kMaxEntries = 5000;

    Q_INVOKABLE void append(qint64 msecs, int level, const QString &area, const QString &message);
    Q_INVOKABLE void clear();
    Q_INVOKABLE int hold();
    Q_INVOKABLE void restoreHeld(int handle);
    Q_INVOKABLE void settleHeld(int handle);
    Q_INVOKABLE void openFolder() const;
    Q_INVOKABLE void markSeen();

    bool errorsUnseen() const { return m_errorsUnseen; }

    int rowCount(const QModelIndex &parent = {}) const override;
    QVariant data(const QModelIndex &index, int role = Qt::DisplayRole) const override;
    QHash<int, QByteArray> roleNames() const override;

signals:
    void errorsUnseenChanged();

private:
    struct Entry { qint64 msecs; int level; QString area, message; int repeats; };
    void setErrorsUnseen(bool unseen);

    QList<Entry> m_entries;
    QHash<int, QList<Entry>> m_held;
    int m_lastHandle = 0;
    bool m_errorsUnseen = false;
    bool m_changing = false;
};

class LogFilterModel : public QSortFilterProxyModel {
    Q_OBJECT
    QML_ANONYMOUS
    Q_PROPERTY(int minLevel READ minLevel WRITE setMinLevel NOTIFY filtersChanged)
    Q_PROPERTY(QStringList areas READ areas WRITE setAreas NOTIFY filtersChanged)
    Q_PROPERTY(QStringList hiddenAreas READ hiddenAreas WRITE setHiddenAreas NOTIFY filtersChanged)
    Q_PROPERTY(QString search READ search WRITE setSearch NOTIFY filtersChanged)
    Q_PROPERTY(int count READ rowCount NOTIFY countChanged)
    Q_PROPERTY(int total READ total NOTIFY countsChanged)
    // per level, entries passing the area and search filters; per area, those passing level and search
    Q_PROPERTY(QVariantList levelCounts READ levelCounts NOTIFY countsChanged)
    Q_PROPERTY(QVariantList areaCounts READ areaCounts NOTIFY countsChanged)
public:
    explicit LogFilterModel(QObject *parent = nullptr);

    void setSourceModel(QAbstractItemModel *source) override;

    int minLevel() const { return m_minLevel; }
    QStringList areas() const { return m_areas; }
    QStringList hiddenAreas() const { return m_hiddenAreas; }
    QString search() const { return m_search; }
    int total() const { countNow(); return m_total; }
    QVariantList levelCounts() const { countNow(); return m_levelCounts; }
    QVariantList areaCounts() const { countNow(); return m_areaCounts; }

    void setMinLevel(int level);
    void setAreas(const QStringList &areas);
    void setHiddenAreas(const QStringList &areas);
    void setSearch(const QString &text);

    // the given rows of this view, or all of them, as log-file lines
    Q_INVOKABLE QString text(const QVariantList &rows = {}) const;
    Q_INVOKABLE QVariantMap entry(int row) const;

signals:
    void filtersChanged();
    void countChanged();
    void countsChanged();

protected:
    bool filterAcceptsRow(int row, const QModelIndex &parent) const override;

private:
    template <typename T, typename U>
    void applyFilter(T &field, const U &value);
    bool found(const QModelIndex &entry) const;
    bool areaShown(const QString &area) const;
    // counts are made when read; the timer only batches the signal while lines stream in
    void countNow() const;
    void countsChangedNow();

    int m_minLevel = LogListModel::Info;
    QStringList m_areas;
    QStringList m_hiddenAreas;
    QString m_search;
    mutable bool m_countsDirty = true;
    mutable int m_total = 0;
    mutable QVariantList m_levelCounts;
    mutable QVariantList m_areaCounts;
    QTimer m_recount;
};

class Log {
public:
    using Level = LogListModel::Level;

    static LogListModel logListModel;

    explicit Log(Level level);
    ~Log();

    Log(const Log &) = delete;
    Log &operator=(const Log &) = delete;

    static void forwardQtMessages();
    static bool isClipboardRetry(const QMessageLogContext &context, const QString &message);
    static bool isPageConsole(const QMessageLogContext &context);

    static QString maskSecrets(QString text);
    static QString oneLine(const QString &text);
    static QString stampOf(qint64 msecs);
    static QString lineOf(const QString &stamp, int level, const QString &area, const QString &message);

    // keeps the last kKeptFiles sessions; appends when another program holds the newest (rotated false)
    static bool openLogFile(QFile &file, const QString &path, bool *rotated = nullptr);
    // until called, lines wait in memory, so a second launch that hands off never touches the log
    static void openFile();
    static constexpr int kKeptFiles = 5;

    // a warning or error was logged on this thread within the last ms
    static bool problemLoggedWithin(int ms);

    static void mark(const char *phase);

    template<typename T>
    Log &operator<<(const T &value) {
        add(toString(value));
        return *this;
    }

    Log &operator<<(const char *v)        { return *this << QString::fromUtf8(v); }
    Log &operator<<(QStringView v)        { return *this << v.toString(); }
    Log &operator<<(const QByteArray &v)  { return *this << QString::fromUtf8(v); }
    Log &operator<<(const std::string &v) { return *this << QString::fromStdString(v); }

private:
    template<typename T>
    static QString toString(const T &value) {
        QString s;
        QDebug(&s).noquote().nospace() << value;
        return s;
    }

    void add(const QString &text);

    QDebug      m_debug;
    Level       m_level;
    qint64      m_msecs;
    QString     m_area;
    QStringList m_fields;
    bool        m_haveArea = false;
};

#define logError() Log(LogListModel::Error)
#define logWarn()  Log(LogListModel::Warning)
#define logInfo()  Log(LogListModel::Info)
#define logDebug() Log(LogListModel::Debug)
