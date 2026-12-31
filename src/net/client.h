#pragma once
#include "net/html.h"
#include "app/async.h"
#include <QDeadlineTimer>
#include <QString>
#include <QByteArray>
#include <QMap>
#include <QJsonDocument>
#include <QJsonObject>
#include <QJsonArray>
#include <QUrl>
#include <QMutex>
#include <functional>
#include <memory>
#include <QVariantMap>

inline constexpr char kFirefoxUserAgent[] =
    "Mozilla/5.0 (Windows NT 10.0; Win64; x64; rv:148.0) Gecko/20100101 Firefox/148.0";
inline constexpr char kChromeUserAgent[] =
    "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/140.0.0.0 Safari/537.36";

// an idle pool thread ends and takes its connections, which Qt itself closes after 120 s
inline constexpr int kIdleThreadMs = 3 * 60 * 1000;

class Client {
public:
    Client(CancelToken cancel = {}, bool verbose = true)
        : m_cancel(std::move(cancel)), m_verbose(verbose) {}

    bool isCancelled() const { return m_cancel.isCancelled(); }
    // wakes early once cancelled
    void sleep(int ms) const;
    const CancelToken &cancelToken() const { return m_cancel; }
    // the pause before a request that failed in passing is tried again; tests shorten it
    static inline int retryDelayMs = 600;
    static inline int usualTimeoutMs = 10000;
    // tests' stand-in server for every site, as in http://127.0.0.1:1234/api.site.com/path
    static inline QString standIn;

    QString lastError() const {
        QMutexLocker lock(&m_error->mutex);
        return m_error->text;
    }
    int lastStatus() const {
        QMutexLocker lock(&m_error->mutex);
        return m_error->status;
    }
    // how many requests failed so far, also with answers after them
    int failures() const {
        QMutexLocker lock(&m_error->mutex);
        return m_error->failures;
    }
    QString setLastError(const QString &message, int status = 0) {
        QMutexLocker lock(&m_error->mutex);
        m_error->status = status;
        m_error->failures += !message.isEmpty();
        return m_error->text = message;
    }

    static QString networkMessage(int error, const QString &host);
    static QString httpMessage(int code, const QString &host);

    static QString urlWithParams(const QString &url, const QMap<QString, QString> &params);
    static QString headerValue(const QMap<QString, QString> &headers, QAnyStringView name) {
        for (auto it = headers.constBegin(); it != headers.constEnd(); ++it)
            if (QAnyStringView::compare(it.key(), name, Qt::CaseInsensitive) == 0) return it.value();
        return {};
    }

    Client withCancel(const CancelToken &secondary) const {
        Client c = *this;
        c.m_cancel = m_cancel.composeWith(secondary);
        return c;
    }

    Client &setBypassEnabled(bool enabled) { m_bypass = enabled; return *this; }

    Client &setStrictTls(bool strict) { m_strictTls = strict; return *this; }

    Client &setFollowRedirects(bool follow) { m_followRedirects = follow; return *this; }

    Client &setCookieJarEnabled(bool enabled) { m_cookieJar = enabled; return *this; }

    Client &setVerbose(bool verbose) { m_verbose = verbose; return *this; }

    // the user's server in mainland China that asks sites from there (scripts/china-relay)
    static void setRelay(const QString &address);
    static QString relay();
    // how it answers, asked now
    QString relayStanding() const;
    // the sites it goes to are those relay.py names; without this only once they turn this address away
    Client &setRelayFirst(bool first) { m_relayFirst = first; return *this; }

    Client withSession(const QString &owner) const {
        Client copy = *this;
        copy.m_session = owner;
        return copy;
    }

    // one of several at once, whose failure is its own
    Client withOwnErrors() const {
        Client copy = *this;
        copy.m_error = std::make_shared<ErrorSlot>();
        return copy;
    }

    Client &setProvider(const QString &name) { m_provider = name; return *this; }

    Client &setTimeout(int ms) { m_timeoutMs = ms; return *this; }
    // its POSTs only ask, so one without an answer is sent again like a GET
    Client &setPostsAsk(bool ask) { m_postsAsk = ask; return *this; }

    Client &setMaxBodyBytes(qint64 bytes) { m_maxBodyBytes = bytes; return *this; }

    using Sink = std::function<bool(int code, const QMap<QString, QString> &headers, const QByteArray &chunk)>;
    Client &setSink(Sink sink) { m_sink = std::move(sink); return *this; }

    struct Response {
        int code = -1;
        bool deadHost = false;
        QString error;
        QUrl finalUrl;
        QMap<QString, QString> headers;
        QString body;
        QByteArray bytes;
        QString errorBody;

        QString header(QAnyStringView name) const { return headerValue(headers, name); }

        QJsonDocument toJson() const {
            if (body.isEmpty()) return {};
            QJsonParseError parseError;
            const auto doc = QJsonDocument::fromJson(body.toUtf8(), &parseError);
            return parseError.error == QJsonParseError::NoError ? doc : QJsonDocument();
        }

        QJsonObject toJsonObject() const { return toJson().object(); }
        QJsonArray  toJsonArray()  const { return toJson().array(); }

        Html toHtml() const { return Html::parse(body); }
    };

    Response get(const QString &url,
                 const QMap<QString, QString> &headers = {},
                 const QMap<QString, QString> &params = {});

    Response getBytes(const QString &url,
                      const QMap<QString, QString> &headers = {},
                      const QMap<QString, QString> &params = {});

    Response post(const QString &url,
                  const QMap<QString, QString> &data,
                  const QMap<QString, QString> &headers = {});

    Response post(const QString &url,
                  const QByteArray &data,
                  const QMap<QString, QString> &headers = {}) {
        return request(POST, url, headers, data);
    }

    Response put(const QString &url,
                 const QMap<QString, QString> &data,
                 const QMap<QString, QString> &headers = {});

    Response patch(const QString &url,
                   const QByteArray &data,
                   const QMap<QString, QString> &headers = {}) {
        return request(PATCH, url, headers, data);
    }

    Response head(const QString &url,
                  const QMap<QString, QString> &headers = {}) {
        return request(HEAD, url, headers);
    }

private:
    enum RequestType { GET, POST, HEAD, PUT, PATCH };
    struct Raw;
    Response request(int type, const QString &url,
                     const QMap<QString, QString> &headers,
                     const QByteArray &postData = {},
                     bool binary = false);
    Response ask(int type, const QString &url, const QMap<QString, QString> &headers, const QByteArray &postData, bool binary);
    Response requestOnce(int type, const QString &url, const QMap<QString, QString> &headers,
                         const QByteArray &postData, bool binary, bool *transient = nullptr,
                         bool retrying = false, bool mayRetry = false);
    Raw fetchViaQt(int type, const QString &url, const QMap<QString, QString> &headers,
                   const QByteArray &postData, const QString &address = {}, int redirects = 0);
    Raw fetchInBrowser(const QString &url, bool binary, const QMap<QString, QString> &headers);

    struct ErrorSlot {
        QMutex  mutex;
        QString text;
        int     status = 0;
        int     failures = 0;
    };
    CancelToken m_cancel;
    std::shared_ptr<ErrorSlot> m_error = std::make_shared<ErrorSlot>();
    QString     m_session;
    QString     m_provider;
    int         m_timeoutMs = usualTimeoutMs;
    bool        m_postsAsk = false;
    qint64      m_maxBodyBytes = 0;
    Sink        m_sink;
    bool        m_verbose = true;
    bool        m_bypass = true;
    bool        m_strictTls = false;
    bool        m_followRedirects = true;
    bool        m_cookieJar = true;
    bool        m_relayFirst = false;
};

namespace Decompress {
QByteArray rawDeflate(const QByteArray &input);
}

namespace ProviderHealth {

void record(const QString &owner, bool ok, qint64 elapsedMs);

QVariantMap statsFor(const QString &owner);

void reset(const QString &owner);

}

class QNetworkRequest;
class QQmlNetworkAccessManagerFactory;

namespace DnsOverHttps {

QString resolve(const QString &host, const CancelToken &cancel = {});

QString cachedAddress(const QString &host);

// empty where Windows finds the host in good time; waits, so not on the GUI thread
QString addressIfSystemFails(const QString &host, const CancelToken &cancel);
// makes Windows be asked again, as after an unanswered request
void doubt(const QString &host);

bool waitForLookups(QDeadlineTimer deadline = QDeadlineTimer(QDeadlineTimer::Forever));

void pin(QNetworkRequest &request, const QString &address);

}

QQmlNetworkAccessManagerFactory *imageNetworkFactory();
