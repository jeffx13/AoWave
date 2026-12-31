#pragma once
#include <QList>
#include <QPointF>
#include <QString>
#include <QtGlobal>
#include <functional>
#include <memory>
#include <QByteArray>
#include <QLocalServer>
#include <QLocalSocket>
#include <QObject>
#include <utility>

class QProcess;

namespace Platform {

QString protect(const QString &plain);

QString unprotect(const QString &blob);

QString simplifiedChinese(const QString &text);
bool isGb2312(char16_t character);
QString traditionalChinese(const QString &text);

QString languageOf(const QString &text);

// start and length of the word around a character, length 0 for a space or a sign
std::pair<int, int> wordAt(const QString &text, int at, const QString &language);

// DER certificate and PKCS#8 key, empty on failure, RSA as Qt's Schannel reads no EC key
struct Identity { QByteArray certificate, key; };
Identity makeIdentity(const QString &commonName);

bool quiet();
// latitude and longitude of the middle of the country Windows is set to
QPointF landAt();

qint64 msSinceProcessStart();

// the heap's free pages, which it would keep for a long while; about a millisecond
void returnFreedMemory();

void keepDisplayAwake();
void allowDisplaySleep();
void keepSystemAwake(bool on);

bool onBattery();

bool resolves(const QString &host, int ms, const std::function<bool()> &cancelled = {});

void closeSocket(qintptr handle);
void resetOnClose(qintptr handle);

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

// ends at once, running no destructor and waiting for no thread
void endProcess(int exitCode);
void endProcessAfter(int ms, int exitCode);

bool replaceFile(const QString &from, const QString &to, QString *error = nullptr);

// ms -1 waits forever, false on a crash, timeout or cancel, and the process is then gone
bool runToEnd(QProcess &process, int ms, const std::function<bool()> &cancelled = {});

// releasing the job ends the process and all it started, null when Windows refused
std::shared_ptr<void> processJob(qint64 pid);
// releasing the job then ends nothing, so a helper left by a finished program lives
void letJobGo(const std::shared_ptr<void> &job);
bool freezeProcess(qint64 pid, bool frozen);

void keepStateInAppFolder(const QString &cacheDir);
QString moduleDir();

}

namespace Aes {

QByteArray ctr(const QByteArray &key, QByteArray counter, const QByteArray &input);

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
    static void holdLaunches(bool on);
    // on quitting, so a launch waits for this copy to end rather than hand its file to it
    void close();
    static inline int confirmMs = 10000;

signals:
    void argumentReceived(const QString &argument);

private:
    enum class Sent { Done, Unconfirmed, NoOwner, NotAnswered };
    Sent send(const QString &argument, int connectMs);
    bool claim(int waitMs);

    QString m_name;
    QLocalServer m_server;
    // held until the process ends, through the teardown after its pipe closes
    void *m_owner = nullptr;
    bool m_owned = false;
    void *m_busy = nullptr;
    static inline SingleInstance *s_listening = nullptr;
};
