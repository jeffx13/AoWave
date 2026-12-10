#pragma once
#include "app/async.h"
#include "providers/provider.h"
#include <QAbstractListModel>
#include <QQmlEngine>
#include <optional>

// a thread of comments, top first or newest, with each comment's replies folded under it
class CommentList : public QAbstractListModel {
    Q_OBJECT
    QML_ELEMENT
    // the site keeps a thread for what was opened, so its tab shows while it loads, fails or is empty
    Q_PROPERTY(bool available READ available NOTIFY changed)
    // loaded, and nobody has written in it
    Q_PROPERTY(bool empty READ empty NOTIFY changed)
    // the site's thread holds reviews
    Q_PROPERTY(bool reviews READ reviews NOTIFY changed)
    // the site's language, which its counts are written in
    Q_PROPERTY(QString language READ language NOTIFY changed)
    Q_PROPERTY(bool loading READ loading NOTIFY changed)
    Q_PROPERTY(QString error READ error NOTIFY changed)
    Q_PROPERTY(qint64 total READ total NOTIFY changed)
    Q_PROPERTY(bool hasMore READ hasMore NOTIFY changed)
    Q_PROPERTY(bool canSort READ canSort NOTIFY changed)
    Q_PROPERTY(bool newest READ newest WRITE setNewest NOTIFY changed)
    // the setting the order is kept in; the player's sidebar keeps its own
    Q_PROPERTY(QString orderKey MEMBER m_orderKey NOTIFY changed)
    // the episode's own thread rather than the show's
    Q_PROPERTY(bool episodeThread READ episodeThread NOTIFY changed)
    // times in the text link to seeks, as in the player
    Q_PROPERTY(bool seekable MEMBER m_seekable NOTIFY seekableChanged)

public:
    enum Roles {
        AuthorRole = Qt::UserRole + 1, AvatarRole, HtmlRole, PicturesRole, PostedAtRole, PostedRole, LikesRole,
        ReplyCountRole, DepthRole, OpenRole, BusyRole, MoreRole, PinnedRole, SpoilerRole, ThreadEndRole,
        ReplyErrorRole, CommentIdRole,
    };

    explicit CommentList(QObject *parent = nullptr);
    ~CommentList() override;

    int rowCount(const QModelIndex &parent = {}) const override;
    QVariant data(const QModelIndex &index, int role) const override;
    QHash<int, QByteArray> roleNames() const override;

    // the episode's thread where the site keeps those, else the show's
    // fetchNow false only names the thread, so a tab knows it is there before it is first shown
    Q_INVOKABLE void open(const QString &providerName, const QString &showLink, const QString &episodeLink = {},
                          bool fetchNow = true);
    Q_INVOKABLE void loadMore();
    Q_INVOKABLE void retry();
    // a comment's replies show or fold; on a More row, the next page of them comes
    Q_INVOKABLE void toggleReplies(int row);
    // the threads a site keeps for a show: {show, episodes}, each true when it has them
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

    // rich text with emotes as pictures and links, times as seek links when seekable
    static QString html(const Comment &comment, bool seekable);
    static int secondsOf(const QString &time);

signals:
    void changed();
    void seekableChanged();

private:
    struct Row {
        Comment comment;
        QString parentId;  // a reply's or a More row's
        bool more = false;
        bool open = false;
        bool busy = false;
        bool failed = false;  // its replies did not come
        QString next;  // on a More row, the replies page it fetches
    };
    struct Result {
        CommentPage page;
        QString error;
    };
    // an order's rows and place, so a switch to it and back shows at once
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
    // the thread was asked for, so an empty answer is kept rather than asked again
    bool m_fetched = false;
    bool m_seekable = false;
    // the order not shown: its first page fetched behind the shown one's, or the place a switch left
    std::optional<Kept> m_other;
    int m_generation = 0;
    CancelToken m_cancel;
    RunSet m_runs;
};
