#pragma once
#include <QList>
#include <QString>
#include <QtGlobal>
#include <functional>
#include <memory>
#include <QByteArray>
#include <QLocalServer>
#include <QLocalSocket>
#include <QObject>

namespace Platform {

QString protect(const QString &plain);

QString unprotect(const QString &blob);

// Windows' own character-for-character Traditional to Simplified Chinese table
QString simplifiedChinese(const QString &text);

// a new self-signed certificate and its PKCS#8 key, both DER, or empty ones on failure; RSA, since
// Qt's Schannel backend reads no EC key
struct Identity { QByteArray certificate, key; };
Identity makeIdentity(const QString &commonName);

bool quiet();

qint64 msSinceProcessStart();

void keepDisplayAwake();
void allowDisplaySleep();

bool onBattery();

void closeSocket(qintptr handle);
void resetOnClose(qintptr handle);

void allowForegroundHandoff();

void notify(const QString &title, const QString &message, std::function<void()> onClicked = {});

struct JumpItem {
    QString title, argument;
    bool operator==(const JumpItem &) const = default;
};
void setJumpList(const QList<JumpItem> &tasks, const QString &category, const QList<JumpItem> &recent);

void setOpenWith(const QStringList &extensions, bool on);
bool openWithRegistered();

double coveredFraction(quintptr window);
void setTopmost(quintptr window, bool topmost);
void restoreWithoutFocus(quintptr window);
void setRoundedCorners(quintptr window, bool rounded);
bool focusPreviousWindow(quintptr window);

QString exeDir();

// ends the process at once: no destructor runs and no thread is waited on
void endProcess(int exitCode);
// ends it after ms unless it has exited by then
void endProcessAfter(int ms, int exitCode);

bool replaceFile(const QString &from, const QString &to, QString *error = nullptr);

// ends the process and every process it started once released, or null when Windows refused
std::shared_ptr<void> processJob(qint64 pid);

void keepStateInAppFolder(const QString &cacheDir);
QString moduleDir();

}

namespace Aes {

QByteArray ctr(const QByteArray &key, QByteArray counter, const QByteArray &input);

QByteArray gcmDecrypt(const QByteArray &key, const QByteArray &iv, const QByteArray &ctWithTag);
QByteArray gcmEncrypt(const QByteArray &key, const QByteArray &iv, const QByteArray &plaintext);

QByteArray cbcDecrypt(const QByteArray &key, const QByteArray &iv, const QByteArray &input);

}

namespace CrashHandler {

void install();

void reportPending();

}

class SingleInstance : public QObject {
    Q_OBJECT
public:
    explicit SingleInstance(const QString &key, QObject *parent = nullptr);
    ~SingleInstance() override;

    bool handOff(const QString &argument);
    bool listen();
    // on quitting, so a launch waits for this copy to end rather than hand its file to it
    void close();
    // how long a launch waits for a running copy to read its line (one still starting reads it once its
    // window has loaded) or for a quitting one to end; tests shorten it
    static inline int confirmMs = 10000;

signals:
    void argumentReceived(const QString &argument);

private:
    enum class Sent { Done, Unconfirmed, NoOwner, NotAnswered };
    Sent send(const QString &argument, int connectMs);
    bool claim(int waitMs);

    QString m_name;
    QLocalServer m_server;
    // held by the running copy until its process ends, through the teardown after its pipe closes
    void *m_owner = nullptr;
    bool m_owned = false;
};
