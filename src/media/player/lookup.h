#pragma once
#include "app/async.h"
#include <QByteArray>
#include <QJsonObject>
#include <QObject>
#include <QVariantList>
#include <functional>
#include <optional>
#include <qqmlintegration.h>

class Client;

namespace Dictionary {

struct Span {
    int from = 0, length = 0;
    bool operator==(const Span &) const = default;
};
// the word around a character; a Japanese one with its endings, which Windows cuts off
Span wordAt(const QString &text, int at, const QString &lang);
// false for a word that leans on the one before, so no row begins there
bool mayBegin(const QString &text, qsizetype from, const QString &before, const QString &lang);

struct Example { QString text, meaning; };
struct Sense {
    // word and reading are set where another word begins
    QString word, reading;
    QString kind, meaning;
    QList<Example> examples;
};
struct Entry {
    QString word, reading;
    // what this word is of the one the meanings are for, such as its plural
    QString form;
    // the stretch of the line it covers, empty if it is just what was asked
    Span said;
    QList<Sense> senses;
    // of the word, whatever its meaning
    QList<Example> examples;
};

struct Question {
    QString text, lang;
    int  at = 0;
    Span word;
};

enum Source { Jisho, Youdao, Wiktionary };
// those that know the language, the best for the wanted one first
QList<Source> sourcesFor(const QString &lang, const QString &into);
// nothing where the site did not answer, an entry without senses where it has none
std::optional<Entry> ask(Client &client, Source source, const Question &question);

// cuts at sentences into pieces of at most bytes, the most the translator takes
QStringList pieces(const QString &text, int bytes = 500);
// empty where it failed, and spent says that the day's free share is used up
QString translate(Client &client, const QString &text, const QString &from, const QString &into, bool *spent);

Entry readJisho(const QJsonObject &answer, const QString &phrase, int span, bool english = false);
Entry readYoudao(const QJsonObject &answer, const QString &lang);
// base is the word it calls this one a form of
Entry readWiktionary(const QJsonObject &answer, const QString &lang, QString *base = nullptr);

}

class Lookup : public QObject {
    Q_OBJECT
    QML_ELEMENT
    QML_UNCREATABLE("one belongs to the player's subtitles")
    Q_PROPERTY(bool         open        READ isOpen      NOTIFY openChanged)
    // under the list of lines, else beside the word in the picture
    Q_PROPERTY(bool         inList      READ inList      NOTIFY changed)
    Q_PROPERTY(QString      word        READ word        NOTIFY changed)
    Q_PROPERTY(QString      reading     READ reading     NOTIFY changed)
    Q_PROPERTY(QString      form        READ form        NOTIFY changed)
    // the font its letters need, empty where the app's own does
    Q_PROPERTY(QString      family      READ family      NOTIFY changed)
    // the dictionaries that know its language, and the sentence
    Q_PROPERTY(QVariantList pages       READ pages       NOTIFY changed)
    Q_PROPERTY(QString      page        READ page        WRITE setPage NOTIFY changed)
    Q_PROPERTY(State        state       READ state       NOTIFY changed)
    Q_PROPERTY(QVariantList senses      READ senses      NOTIFY changed)
    Q_PROPERTY(QVariantList examples    READ examples    NOTIFY changed)
    Q_PROPERTY(QString      sentence    READ sentence    NOTIFY changed)
    Q_PROPERTY(int          from        READ from        NOTIFY changed)
    Q_PROPERTY(int          length      READ length      NOTIFY changed)
    // what the other subtitle says meanwhile
    Q_PROPERTY(QString      other       READ other       NOTIFY changed)
    Q_PROPERTY(QString      otherFamily READ otherFamily NOTIFY changed)
    Q_PROPERTY(bool         translatable READ translatable NOTIFY changed)
    Q_PROPERTY(bool         translating READ translating NOTIFY changed)
    Q_PROPERTY(QString      translation READ translation NOTIFY changed)
    // why there is no translation
    Q_PROPERTY(QString      trouble     READ trouble     NOTIFY changed)
public:
    enum State { Asking, Found, Nothing, Failed };
    Q_ENUM(State)

    explicit Lookup(QObject *parent = nullptr);
    ~Lookup() override;

    bool isOpen() const { return m_open; }
    bool inList() const { return m_inList; }
    QString word() const { return m_entry.word.isEmpty() ? m_word : m_entry.word; }
    QString reading() const { return m_entry.reading; }
    QString form() const { return m_entry.form; }
    QString family() const;
    QVariantList pages() const;
    QString page() const { return m_page; }
    void setPage(const QString &page);
    State state() const { return m_state; }
    QVariantList senses() const;
    QVariantList examples() const;
    QString sentence() const { return m_question.text; }
    int from() const { return m_question.word.from; }
    int length() const { return m_question.word.length; }
    int slot() const { return m_slot; }
    QString other() const { return m_other; }
    QString otherFamily() const;
    bool translatable() const { return !m_into.isEmpty(); }
    bool translating() const { return m_translating; }
    QString translation() const { return m_translation; }
    QString trouble() const { return m_trouble; }

    // the clicked line, and the other subtitle's, which is empty with one subtitle
    struct Clicked {
        QString text, lang;
        int     at = 0, slot = 0;
        QString other, otherLang;
        bool    inList = false;
    };
    // false if there is no word there
    bool show(const Clicked &clicked);
    Q_INVOKABLE void close();
    // to the dictionary beside this one
    Q_INVOKABLE void step(int by);
    Q_INVOKABLE void retry();
    Q_INVOKABLE void translate();
    Q_INVOKABLE void speak(double volume);

    // tests hear nothing
    static inline std::function<void(const QByteArray &, double)> play;
    static inline std::function<bool(const QString &, const QString &, double)> say;

signals:
    void openChanged();
    void changed();
    void silent();

private:
    bool m_open = false, m_inList = false;
    Dictionary::Question m_question;
    int m_slot = 0;
    QString m_word, m_other, m_otherLang, m_into, m_page;
    QList<Dictionary::Source> m_sources;
    // goes on to the next dictionary by itself where one has nothing, until one is picked
    bool m_searching = false;
    // the first one that did not answer meanwhile
    std::optional<Dictionary::Source> m_silent;
    State m_state = Asking;
    Dictionary::Entry m_entry;
    bool m_translating = false;
    QString m_translation, m_trouble;
    // counts the asks, so an answer for the word before is dropped
    quint64 m_asked = 0;
    CancelToken m_cancel;
    RunSet m_runs;
    void turnTo(const QString &page);
    void take(Dictionary::Source source, const std::optional<Dictionary::Entry> &entry);
};
