#pragma once
#include <QHash>
#include <QObject>
#include <QStringList>
#include <QVariantMap>
#include <qqmlintegration.h>

class Shortcuts : public QObject {
    Q_OBJECT
    QML_ANONYMOUS
    Q_PROPERTY(QVariantMap bindings READ bindings NOTIFY changed)
    Q_PROPERTY(QVariantList actions READ actions NOTIFY changed)

public:
    explicit Shortcuts(QObject *parent = nullptr);
    ~Shortcuts() override;

    Q_INVOKABLE static QString keyText(int key, int modifiers);
    // the action a key runs where group's keys work (its own and the app's); any group's when empty
    Q_INVOKABLE QString actionFor(const QString &keyText, const QString &group = {}) const;
    Q_INVOKABLE QString groupOf(const QString &action) const;
    // replaces old, or when old is empty is added beside the action's keys
    Q_INVOKABLE void setKey(const QString &action, const QString &keyText, const QString &old = {});
    Q_INVOKABLE void reset(const QString &action);
    Q_INVOKABLE void resetAll();
    Q_INVOKABLE void restore(const QVariantMap &bindings);
    static QString firstKey(const QString &action);

    QVariantMap bindings() const;
    QVariantList actions() const;

signals:
    void changed();

private:
    struct Action {
        const char *id;
        const char *group;
        const char *card;
        QStringList defaults;
    };
    void save(const QString &action);
    void load();
    void takeKey(const QString &action, const QString &keyText);

    QList<Action> m_actions;
    QHash<QString, QStringList> m_keys;
};
