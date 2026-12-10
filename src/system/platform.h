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

// Windows' own character-for-character Traditional to Simplified Chinese table
QString simplifiedChinese(const QString &text);
bool isGb2312(char16_t character);
// ambiguous, as one Simplified character can stand for several
QString traditionalChinese(const QString &text);

// the likeliest language of a text's words, as Windows names it; for a few lines a guess
QString languageOf(const QString &text);

// where the word around a character begins and how long it is, 0 for a space or a sign
std::pair<int, int> wordAt(const QString &text, int at, const QString &language);

// certificate and PKCS#8 key in DER, empty on failure; RSA as Qt's Schannel reads no EC key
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
// the PC stays on while its screen may go off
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

// waits for a started program, forever with -1; false where it never ran, crashed, took longer or was
// cancelled, and then it is gone
bool runToEnd(QProcess &process, int ms, const std::function<bool()> &cancelled = {});

// ends the process and every process it started once released, or null when Windows refused
std::shared_ptr<void> processJob(qint64 pid);
// releasing the job then ends nothing, for a program that ran to its end and left a helper behind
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
    // a launch waits without limit while the listening copy still has a file to finish
    static void holdLaunches(bool on);
    // on quitting, so a launch waits for this copy to end rather than hand its file to it
    void close();
    // wait for a copy to read the line (once its window loads) or to quit; tests shorten it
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
