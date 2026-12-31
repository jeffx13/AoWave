#pragma once
#include "app/async.h"
#include "providers/provider.h"
#include <QAbstractListModel>
#include <QQmlEngine>
#include <optional>

class CommentList : public QAbstractListModel {
    Q_OBJECT
    QML_ELEMENT
    Q_PROPERTY(bool available READ available NOTIFY changed)
    Q_PROPERTY(bool empty READ empty NOTIFY changed)
    Q_PROPERTY(bool reviews READ reviews NOTIFY changed)
    Q_PROPERTY(QString language READ language NOTIFY changed)
    Q_PROPERTY(bool loading READ loading NOTIFY changed)
    Q_PROPERTY(QString error READ error NOTIFY changed)
    Q_PROPERTY(qint64 total READ total NOTIFY changed)
    Q_PROPERTY(bool hasMore READ hasMore NOTIFY changed)
    Q_PROPERTY(bool canSort READ canSort NOTIFY changed)
    Q_PROPERTY(bool newest READ newest WRITE setNewest NOTIFY changed)
    Q_PROPERTY(QString orderKey MEMBER m_orderKey NOTIFY changed)
    Q_PROPERTY(bool episodeThread READ episodeThread NOTIFY changed)
    Q_PROPERTY(bool seekable MEMBER m_seekable NOTIFY seekableChanged)

public:
    enum Roles {
        AuthorRole = Qt::UserRole + 1, AvatarRole, HtmlRole, PicturesRole, PostedAtRole, PostedRole, LikesRole,
        ReplyCountRole, DepthRole, OpenRole, BusyRole, MoreRole, PinnedRole, SpoilerRole, ThreadEndRole,
        ReplyErrorRole, NoRepliesRole, CommentIdRole, ForeignRole, MeaningRole, TranslatingRole, TroubleRole,
    };

    explicit CommentList(QObject *parent = nullptr);
    ~CommentList() override;

    int rowCount(const QModelIndex &parent = {}) const override;
    QVariant data(const QModelIndex &index, int role) const override;
    QHash<int, QByteArray> roleNames() const override;

    Q_INVOKABLE void open(const QString &providerName, const QString &showLink, const QString &episodeLink = {},
                          bool fetchNow = true);
    Q_INVOKABLE void loadMore();
    Q_INVOKABLE void retry();
    Q_INVOKABLE void toggleReplies(int row);
    Q_INVOKABLE void translate(int row);
    // {show, episodes}, true where the site keeps that kind of thread
    Q_INVOKABLE QVariantMap threadsOf(const QString &providerName, const QString &showLink) const;

    bool available() const { return m_source != nullptr; }
    bool empty() const { return m_source && !m_loading && m_error.isEmpty() && m_rows.isEmpty(); }
    bool reviews() const { return m_source && m_source->reviews(); }
    QString language() const;
    bool loading() const { return m_loading; }
    QString error() const { return m_error; }
    qint64 total() const { return m_total; }
    bool hasMore() const { return !m_next.isEmpty() && !m_loading; }
    bool canSort() const { return m_source && m_source->sortsNewest(); }
    bool newest() const { return m_newest; }
    void setNewest(bool newest);
    bool episodeThread() const { return !m_request.episodeLink.isEmpty(); }

    static QString html(const Comment &comment, bool seekable);
    static int secondsOf(const QString &time);
    static QString languageOf(const QString &text, const QString &site);

signals:
    void changed();
    void seekableChanged();

private:
    struct Row {
        Comment comment;
        QString parentId;
        bool more = false;
        bool open = false;
        bool busy = false;
        bool failed = false;
        bool none = false;    // the site counts replies it does not send
        QString next;
        // the translation once asked for, or why it failed
        QString meaning, trouble;
        bool translating = false;
    };
    struct Result {
        CommentPage page;
        QString error;
    };
    struct Kept {
        QList<Row> rows;
        QHash<QString, QList<Comment>> sentReplies;
        QString next;
        qint64 total = -1;
    };
    QFuture<Result> fetch(const CommentRequest &request);
    void start(bool fetchNow = true);
    void fetchOther();
    void onPage(int generation, const Result &result);
    QList<Row> newRows(const QList<Comment> &comments, bool pastShown) const;
    void insertReplies(const QString &parentId, const QList<Comment> &replies, const QString &next);
    int rowOf(const QString &id) const;
    void threadEndChanged(int row);

    CommentSource *m_source = nullptr;
    QString m_providerName;
    CommentRequest m_request;
    QList<Row> m_rows;
    QHash<QString, QList<Comment>> m_sentReplies;
    QString m_next;
    QString m_error;
    qint64 m_total = -1;
    bool m_newest = false;
    QString m_orderKey = QStringLiteral("comments/newest");
    bool m_loading = false;
    bool m_fetched = false;
    bool m_seekable = false;
    std::optional<Kept> m_other;
    int m_generation = 0;
    CancelToken m_cancel;
    RunSet m_runs;
};
