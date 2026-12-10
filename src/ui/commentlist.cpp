#include "ui/commentlist.h"
#include "app/exception.h"
#include "app/logger.h"
#include "app/settings.h"
#include "media/player/lookup.h"
#include "media/player/tracks.h"
#include "net/client.h"
#include "providers/providerlist.h"
#include <QRegularExpression>
#include <QtConcurrent/QtConcurrentRun>

namespace {

QString ownLanguage() { return TrackLanguage::of(Settings::instance().uiLanguage()); }

QString spoken(QString text) {
    static const QRegularExpression emote(QStringLiteral("\\[[^\\[\\]\\n]{1,32}\\]"));
    return text.remove(emote);
}

}

CommentList::CommentList(QObject *parent) : QAbstractListModel(parent) {}

CommentList::~CommentList() {
    m_cancel.cancel();
    m_runs.waitAll("CommentList fetch");
}

int CommentList::rowCount(const QModelIndex &parent) const {
    return parent.isValid() ? 0 : int(m_rows.size());
}

QVariant CommentList::data(const QModelIndex &index, int role) const {
    if (!index.isValid() || index.row() >= m_rows.size()) return {};
    const Row &row = m_rows.at(index.row());
    const Comment &comment = row.comment;
    switch (role) {
    case AuthorRole:     return comment.author;
    case AvatarRole:     return webAddress(QUrl(comment.avatar)) ? comment.avatar : QString();
    case HtmlRole:       return html(comment, m_seekable);
    case PicturesRole: {
        QStringList pictures = comment.pictures;
        pictures.removeIf([](const QString &picture) { return !webAddress(QUrl(picture)); });
        return pictures;
    }
    case PostedAtRole:   return comment.postedAt;
    case PostedRole:     return comment.posted;
    case LikesRole:      return comment.likes;
    case ReplyCountRole: return comment.replyCount;
    case DepthRole:      return row.parentId.isEmpty() ? 0 : 1;
    case OpenRole:       return row.open;
    case BusyRole:       return row.busy;
    case MoreRole:       return row.more;
    case PinnedRole:     return comment.pinned;
    case SpoilerRole:    return comment.spoiler;
    case ThreadEndRole:  return index.row() + 1 >= m_rows.size() || m_rows.at(index.row() + 1).parentId.isEmpty();
    case ReplyErrorRole: return row.failed;
    case NoRepliesRole:  return row.none;
    case CommentIdRole:  return comment.id;
    case ForeignRole:    return !row.more && !ownLanguage().startsWith(languageOf(spoken(comment.text), language()));
    case MeaningRole:    return row.meaning;
    case TranslatingRole: return row.translating;
    case TroubleRole:    return row.trouble;
    }
    return {};
}

QHash<int, QByteArray> CommentList::roleNames() const {
    return {{AuthorRole, "author"}, {AvatarRole, "avatar"}, {HtmlRole, "html"}, {PicturesRole, "pictures"},
            {PostedAtRole, "postedAt"}, {PostedRole, "posted"}, {LikesRole, "likes"}, {ReplyCountRole, "replyCount"},
            {DepthRole, "depth"}, {OpenRole, "open"}, {BusyRole, "busy"}, {MoreRole, "more"},
            {PinnedRole, "pinned"}, {SpoilerRole, "spoiler"}, {ThreadEndRole, "threadEnd"},
            {ReplyErrorRole, "replyFailed"}, {NoRepliesRole, "noReplies"}, {CommentIdRole, "commentId"}, {ForeignRole, "foreign"}, {MeaningRole, "meaning"},
            {TranslatingRole, "translating"}, {TroubleRole, "trouble"}};
}

void CommentList::open(const QString &providerName, const QString &showLink, const QString &episodeLink, bool fetchNow) {
    Provider *provider = ProviderList::byName(providerName);
    CommentSource *source = provider ? provider->commentSource() : nullptr;
    CommentRequest request;
    request.showLink = showLink;
    if (source && !episodeLink.isEmpty() && source->episodeThreads(showLink)) request.episodeLink = episodeLink;
    else if (!source || showLink.isEmpty() || !source->showThread(showLink)) source = nullptr;
    // the same thread again keeps its place, unless it was never asked for or failed
    if (source == m_source && request.showLink == m_request.showLink && request.episodeLink == m_request.episodeLink
        && (m_loading || !m_rows.isEmpty() || (m_fetched && m_error.isEmpty())))
        return;
    m_source = source;
    m_providerName = providerName;
    m_request = request;
    start(fetchNow);
}

QString CommentList::language() const {
    const Provider *provider = ProviderList::byName(m_providerName);
    return provider ? provider->language() : QString();
}

QVariantMap CommentList::threadsOf(const QString &providerName, const QString &showLink) const {
    Provider *provider = ProviderList::byName(providerName);
    CommentSource *source = provider ? provider->commentSource() : nullptr;
    const bool known = source && !showLink.isEmpty();
    return {{QStringLiteral("show"), known && source->showThread(showLink)},
            {QStringLiteral("episodes"), known && source->episodeThreads(showLink)}};
}

void CommentList::setNewest(bool newest) {
    if (m_newest == newest) return;
    m_newest = newest;
    Settings::instance().setValue(m_orderKey, newest);
    if (!m_other) {
        start();
        return;
    }
    // the other order is already here, so it shows at once and this one waits for a switch back
    Kept other = std::move(*m_other);
    m_other.reset();
    m_cancel.cancel();
    m_cancel = CancelToken{};
    ++m_generation;
    beginResetModel();
    Kept shown{std::exchange(m_rows, std::move(other.rows)), std::exchange(m_sentReplies, std::move(other.sentReplies)),
               m_next, m_total};
    endResetModel();
    // a page or replies on their way belong to the order left, and the generation drops them
    for (Row &row : shown.rows) row.busy = row.translating = false;
    if (!shown.rows.isEmpty()) m_other = std::move(shown);
    m_next = other.next;
    m_total = other.total;
    m_error.clear();
    m_loading = false;
    m_request.newest = m_newest;
    m_request.cursor.clear();
    emit changed();
}

void CommentList::retry() {
    if (m_rows.isEmpty()) start();
    else loadMore();
}

void CommentList::start(bool fetchNow) {
    // an order never picked in the sidebar starts as Details' is
    m_newest = Settings::instance().value(m_orderKey, Settings::instance().value(QStringLiteral("comments/newest"))).toBool();
    m_cancel.cancel();
    m_cancel = CancelToken{};
    ++m_generation;
    beginResetModel();
    m_rows.clear();
    endResetModel();
    m_sentReplies.clear();
    m_next.clear();
    m_error.clear();
    m_other.reset();
    m_total = -1;
    m_loading = fetchNow && m_source != nullptr;
    m_fetched = m_loading;
    emit changed();
    if (!m_source || !fetchNow) return;
    m_request.newest = m_newest;
    m_request.cursor.clear();
    const int generation = m_generation;
    fetch(m_request).then(this, [this, generation](const Result &result) {
        onPage(generation, result);
        if (generation == m_generation && !m_rows.isEmpty() && canSort()) fetchOther();
    });
}

// the other order's first page, so a switch to it shows at once
void CommentList::fetchOther() {
    CommentRequest request = m_request;
    request.newest = !m_newest;
    request.cursor.clear();
    const int generation = m_generation;
    fetch(request).then(this, [this, generation](const Result &result) {
        if (generation != m_generation || m_other || result.page.comments.isEmpty()) return;
        const CommentPage &page = result.page;
        Kept other{newRows(page.comments, false), page.replies, {}, page.total >= 0 ? page.total : m_total};
        if (!other.rows.isEmpty()) other.next = page.next;
        m_other = std::move(other);
    });
}

// skips those shown, as a growing thread can repeat a comment of the page before
QList<CommentList::Row> CommentList::newRows(const QList<Comment> &comments, bool pastShown) const {
    QList<Row> rows;
    QSet<QString> added;
    for (const Comment &comment : comments) {
        if (added.contains(comment.id) || (pastShown && rowOf(comment.id) >= 0)) continue;
        added.insert(comment.id);
        rows.append(Row{comment});
    }
    return rows;
}

void CommentList::loadMore() {
    if (!m_source || m_loading || m_next.isEmpty()) return;
    m_loading = true;
    m_error.clear();
    emit changed();
    CommentRequest request = m_request;
    request.cursor = m_next;
    const int generation = m_generation;
    fetch(request).then(this, [this, generation](const Result &result) { onPage(generation, result); });
}

QFuture<CommentList::Result> CommentList::fetch(const CommentRequest &request) {
    return m_runs.add(QtConcurrent::run([source = m_source, name = m_providerName, request, cancel = m_cancel] {
        Client client(cancel);
        client.setProvider(name);
        Result result;
        try {
            result.page = source->fetchComments(&client, request);
        } catch (const AppException &e) {
            result.error = e.message();
        } catch (const std::exception &e) {
            result.error = QString::fromUtf8(e.what());
        }
        if (result.page.comments.isEmpty() && result.error.isEmpty()) result.error = client.lastError();
        return result;
    }));
}

void CommentList::onPage(int generation, const Result &result) {
    if (generation != m_generation) return;
    m_loading = false;
    const CommentPage &page = result.page;
    if (page.comments.isEmpty() && !result.error.isEmpty()) {
        logWarn() << "Sources" << m_providerName + QLatin1Char(':') << "comments:" << result.error;
        m_error = result.error;
        emit changed();
        return;
    }
    if (page.total >= 0) m_total = page.total;
    for (auto it = page.replies.cbegin(); it != page.replies.cend(); ++it) m_sentReplies.insert(it.key(), it.value());
    const QList<Row> rows = newRows(page.comments, true);
    // a page with nothing new ends the thread rather than ask again
    m_next = rows.isEmpty() ? QString() : page.next;
    if (!rows.isEmpty()) {
        beginInsertRows({}, int(m_rows.size()), int(m_rows.size() + rows.size() - 1));
        m_rows.append(rows);
        endInsertRows();
    }
    emit changed();
}

int CommentList::rowOf(const QString &id) const {
    for (int i = 0; i < m_rows.size(); ++i)
        if (m_rows.at(i).parentId.isEmpty() && m_rows.at(i).comment.id == id) return i;
    return -1;
}

void CommentList::toggleReplies(int at) {
    if (!m_source || at < 0 || at >= m_rows.size() || m_rows.at(at).busy) return;
    const Row row = m_rows.at(at);
    // replies fold one level deep
    if (!row.parentId.isEmpty() && !row.more) return;
    if (!row.more && row.open) {
        qsizetype end = at + 1;
        while (end < m_rows.size() && m_rows.at(end).parentId == row.comment.id) ++end;
        if (end > at + 1) {
            beginRemoveRows({}, at + 1, int(end - 1));
            m_rows.remove(at + 1, end - at - 1);
            endRemoveRows();
        }
        m_rows[at].open = false;
        m_rows[at].failed = false;
        emit dataChanged(index(at), index(at), {OpenRole, ThreadEndRole, ReplyErrorRole});
        return;
    }
    if (!row.more && row.comment.replyCount <= 0) return;
    const QString parentId = row.more ? row.parentId : row.comment.id;
    if (!row.more) {
        const QList<Comment> sent = m_sentReplies.value(parentId);
        if (!sent.isEmpty() && sent.size() >= row.comment.replyCount) {
            m_rows[at].open = true;
            emit dataChanged(index(at), index(at), {OpenRole});
            insertReplies(parentId, sent, {});
            return;
        }
    }
    m_rows[at].busy = true;
    m_rows[at].failed = false;
    emit dataChanged(index(at), index(at), {BusyRole, ReplyErrorRole});
    CommentRequest request = m_request;
    request.cursor = row.more ? row.next : QString();
    request.parentId = parentId;
    request.parentMore = m_rows.at(rowOf(parentId)).comment.more;
    const int generation = m_generation;
    fetch(request).then(this, [this, generation, parentId, more = row.more](const Result &result) {
        if (generation != m_generation) return;
        const int parent = rowOf(parentId);
        if (parent < 0) return;
        for (int i = parent; i < m_rows.size() && (i == parent || m_rows.at(i).parentId == parentId); ++i) {
            if (!m_rows.at(i).busy) continue;
            m_rows[i].busy = false;
            emit dataChanged(index(i), index(i), {BusyRole});
        }
        // folded while a later page loaded, which would show on its own
        if (more && !m_rows.at(parent).open) return;
        if (result.page.comments.isEmpty()) {
            if (result.error.isEmpty()) {
                if (more) return insertReplies(parentId, {}, {});
                m_rows[parent].none = true;
                emit dataChanged(index(parent), index(parent), {NoRepliesRole});
                return;
            }
            logWarn() << "Sources" << m_providerName + QLatin1Char(':') << "replies:" << result.error;
            // a failure shows on the row that asked, the parent's reply count or the More row
            int asked = parent;
            if (more)
                for (int i = parent + 1; i < m_rows.size() && m_rows.at(i).parentId == parentId; ++i)
                    if (m_rows.at(i).more) { asked = i; break; }
            m_rows[asked].failed = true;
            emit dataChanged(index(asked), index(asked), {ReplyErrorRole});
            return;
        }
        m_rows[parent].open = true;
        emit dataChanged(index(parent), index(parent), {OpenRole});
        insertReplies(parentId, result.page.comments, result.page.next);
    });
}

void CommentList::insertReplies(const QString &parentId, const QList<Comment> &replies, const QString &next) {
    const int parent = rowOf(parentId);
    if (parent < 0) return;
    int at = parent + 1;
    QSet<QString> shown;
    while (at < m_rows.size() && m_rows.at(at).parentId == parentId && !m_rows.at(at).more)
        shown.insert(m_rows.at(at++).comment.id);
    if (at < m_rows.size() && m_rows.at(at).parentId == parentId) {
        beginRemoveRows({}, at, at);
        m_rows.removeAt(at);
        endRemoveRows();
        threadEndChanged(at - 1);
    }
    QList<Row> rows;
    for (const Comment &reply : replies) {
        if (shown.contains(reply.id)) continue;
        shown.insert(reply.id);
        rows.append(Row{reply, parentId});
    }
    if (!next.isEmpty() && !rows.isEmpty()) {
        Row more;
        more.parentId = parentId;
        more.more = true;
        more.next = next;
        rows.append(more);
    }
    if (rows.isEmpty()) return;
    beginInsertRows({}, at, int(at + rows.size() - 1));
    for (qsizetype i = 0; i < rows.size(); ++i) m_rows.insert(at + i, rows.at(i));
    endInsertRows();
    threadEndChanged(at - 1);
}

// a row knows by the next one that it ends a card, so an insert or removal changes it
void CommentList::threadEndChanged(int row) {
    if (row >= 0 && row < m_rows.size()) emit dataChanged(index(row), index(row), {ThreadEndRole});
}

QString CommentList::languageOf(const QString &text, const QString &site) {
    int han = 0, latin = 0;
    for (const char32_t c : text.toUcs4())
        switch (QChar::script(c)) {
        case QChar::Script_Hiragana:
        case QChar::Script_Katakana: return QStringLiteral("ja");
        case QChar::Script_Hangul:   return QStringLiteral("ko");
        case QChar::Script_Cyrillic: return QStringLiteral("ru");
        case QChar::Script_Han:      ++han; break;
        case QChar::Script_Latin:    ++latin; break;
        default: break;
        }
    if (han + latin == 0) return {};
    const QString of = site.section(QLatin1Char('_'), 0, 0).section(QLatin1Char('-'), 0, 0);
    const bool asian = of == QLatin1String("zh") || of == QLatin1String("ja") || of == QLatin1String("ko");
    // a Chinese comment may name a show in Latin letters
    if (han * 3 > latin) return of == QLatin1String("ja") ? of : QStringLiteral("zh");
    return of.isEmpty() || asian ? QStringLiteral("en") : of;
}

void CommentList::translate(int at) {
    if (at < 0 || at >= m_rows.size() || m_rows.at(at).translating) return;
    const QString text = spoken(m_rows.at(at).comment.text);
    const auto say = [this, id = m_rows.at(at).comment.id, parentId = m_rows.at(at).parentId](bool busy, const QString &meaning, const QString &trouble) {
        const auto row = std::find_if(m_rows.begin(), m_rows.end(), [&](const Row &one) {
            return !one.more && one.comment.id == id && one.parentId == parentId;
        });
        if (row == m_rows.end()) return;
        row->translating = busy;
        row->meaning = meaning;
        row->trouble = trouble;
        const QModelIndex changed = index(int(row - m_rows.begin()));
        emit dataChanged(changed, changed, {MeaningRole, TranslatingRole, TroubleRole});
    };
    say(true, {}, {});
    m_runs.add(QtConcurrent::run([this, say, text, from = languageOf(text, language()), into = ownLanguage(), cancel = m_cancel] {
        Client client(cancel);
        bool spent = false;
        const QString meaning = Dictionary::translate(client, text, from, into, &spent);
        QMetaObject::invokeMethod(this, [say, cancel, meaning, spent] {
            // the list was changed or reordered since this was asked for
            if (cancel.isCancelled()) return;
            say(false, meaning, !meaning.isEmpty() ? QString() : spent ? Lookup::tr("Today's free translations are used up") : Lookup::tr("Could not translate"));
        }, Qt::QueuedConnection);
    }));
}

int CommentList::secondsOf(const QString &time) {
    int seconds = 0;
    for (const QString &part : time.split(QLatin1Char(':'))) seconds = seconds * 60 + part.toInt();
    return seconds;
}

QString CommentList::html(const Comment &comment, bool seekable) {
    // one pass so no emote lands inside a link; links stop at brackets, end punctuation, Markdown
    static const QRegularExpression token(QStringLiteral(
        R"((https?://[^\s<>"\[\]\x{E000}-\x{E003}]*[^\s<>"\[\].,!?;:)\x{E000}-\x{E003}])|(?<![\d:])((?:\d{1,2}:)?[0-5]?\d:[0-5]\d)(?![\d:])|(\[[^\[\]\n]{1,32}\]))"));
    // bold and italic become private-use marks before escaping, and tags after it
    static const QRegularExpression bold(QStringLiteral(R"((?<![\w*])\*\*(?=\S)([^\n]+?)(?<=\S)\*\*(?![\w*])|(?<!\w)__(?=\S)([^\n]+?)(?<=\S)__(?!\w))"));
    static const QRegularExpression italic(QStringLiteral(R"((?<![\w*])\*(?=[^\s*])([^*\n]+?)(?<=\S)\*(?![\w*])|(?<!\w)_(?=[^\s_])([^_\n]+?)(?<=\S)_(?!\w))"));
    static const QRegularExpression marks(QStringLiteral(R"([\x{E000}-\x{E003}])"));
    QString text = comment.text;
    if (comment.markdown) {
        text.remove(marks);
        text.replace(bold, QChar(0xE000) + QStringLiteral(R"(\1\2)") + QChar(0xE001));
        text.replace(italic, QChar(0xE002) + QStringLiteral(R"(\1\2)") + QChar(0xE003));
    }
    QString out;
    qsizetype from = 0;
    for (auto it = token.globalMatch(text); it.hasNext();) {
        const auto match = it.next();
        out += text.mid(from, match.capturedStart() - from).toHtmlEscaped();
        from = match.capturedEnd();
        const QString found = match.captured().toHtmlEscaped();
        if (match.hasCaptured(1)) out += QStringLiteral("<a href=\"%1\">%1</a>").arg(found);
        else if (match.hasCaptured(2) && seekable)
            out += QStringLiteral("<a href=\"seek:%1\">%2</a>").arg(secondsOf(match.captured(2))).arg(found);
        else if (const QString emote = comment.emotes.value(match.captured(3)); match.hasCaptured(3) && webAddress(QUrl(emote)))
            out += QStringLiteral("<img src=\"%1\" width=\"22\" height=\"22\">").arg(emote.toHtmlEscaped());
        else out += found;
    }
    out += text.mid(from).toHtmlEscaped();
    if (comment.markdown)
        out.replace(QChar(0xE000), QLatin1String("<b>")).replace(QChar(0xE001), QLatin1String("</b>"))
           .replace(QChar(0xE002), QLatin1String("<i>")).replace(QChar(0xE003), QLatin1String("</i>"));
    return out.replace(QLatin1Char('\n'), QLatin1String("<br>"));
}
