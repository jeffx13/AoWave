#pragma once
#include <QString>
#include <QObject>
#include <QEvent>
#include <QMouseEvent>
#include <QWindow>
#include <QQuickWindow>
#include <QQuickItem>
#include <QContextMenuEvent>
#include <QCoreApplication>
#include <QGuiApplication>
#include <QDateTime>
#include <QThread>
#include <optional>
#include <QTimer>
#include <QPointer>
#include "app/qmlsingleton.h"
#include "app/logger.h"

class MainWindow : public QObject
{
    Q_OBJECT
public:
    enum Page {
        Browse = 0,
        Details = 1,
        Library = 2,
        Player = 3,
        Downloads = 4,
        Logs = 5,
        Settings = 6,
        History = 7
    };
    Q_ENUM(Page)

public:
    // action "play" makes Try again replay the episode; the player's page shows the message itself
    void reportError(const QString &message, const QString &header, const QString &action = QString()) {
        report(message, header, Error, action);
    }

    // news takes a header; without one it answers the user's own click
    void reportInfo(const QString &message, const QString &header = QString()) {
        report(message, header, Info);
    }

    // for what the user just did, brief and never kept in the bell
    void reportDone(const QString &message) {
        report(message, QString(), Done);
    }

    void reportWarning(const QString &message, const QString &header, const QString &action = QString()) {
        report(message, header, Warning, action);
    }

    Q_INVOKABLE void notificationClosed() { m_onScreen.clear(); }

    void navigateTo(Page page) {
        emit navigateRequested(page);
    }

    Q_INVOKABLE void setPage(int page);
    Page page() const { return m_page; }

    void installPointerFilter() { QCoreApplication::instance()->installEventFilter(this); }

    // these leave the binding a page gave currentIndex, where an assignment in QML would end it
    Q_INVOKABLE void setEntry(QObject *comboBox, int row) { comboBox->setProperty("currentIndex", row); }
    Q_INVOKABLE void pickEntry(QObject *comboBox, int row) {
        setEntry(comboBox, row);
        QMetaObject::invokeMethod(comboBox, "activated", row);
    }
    // for what covers the page without being a popup, where Tab would lead on beneath it
    Q_INVOKABLE static void keepTabIn(QQuickItem *item);

    Q_INVOKABLE void replayRightClick(qint64 openedAt) {
        if (m_rightPress.at <= openedAt || QDateTime::currentMSecsSinceEpoch() - m_rightPress.at > 1000) return;
        m_rightPress.at = 0;
        // the window under the press, since a menu in a window of its own takes the press itself
        QTimer::singleShot(0, this, [global = m_rightPress.global] {
            QWindow *window = QGuiApplication::topLevelAt(global.toPoint());
            if (!window) return;
            const QPointF position = window->mapFromGlobal(global);
            QMouseEvent down(QEvent::MouseButtonPress, position, global, Qt::RightButton, Qt::RightButton, Qt::NoModifier);
            QMouseEvent up(QEvent::MouseButtonRelease, position, global, Qt::RightButton, Qt::NoButton, Qt::NoModifier);
            QCoreApplication::sendEvent(window, &down);
            QCoreApplication::sendEvent(window, &up);
            if (!up.isAccepted()) {
                QContextMenuEvent menu(QContextMenuEvent::Mouse, position.toPoint(), global.toPoint());
                QCoreApplication::sendEvent(window, &menu);
            }
        });
    }

private:
    enum Kind { Done, Info, Warning, Error };
    // shown text logs at Debug when the caller's warning or error already records the cause
    void report(const QString &message, const QString &header, Kind kind, const QString &action = QString(),
                std::optional<bool> causeLogged = std::nullopt) {
        const bool logged = causeLogged.value_or(Log::problemLoggedWithin(1500));
        if (QThread::currentThread() != thread()) {
            QMetaObject::invokeMethod(this, [this, message, header, kind, action, logged]() {
                report(message, header, kind, action, logged);
            }, Qt::QueuedConnection);
            return;
        }
        const QString key = header + QLatin1Char('\x1f') + message;
        if (key == m_onScreen) return;
        m_onScreen = key;
        Log(logged ? LogListModel::Debug : kind == Error ? LogListModel::Error : kind == Warning ? LogListModel::Warning
                                                                                           : LogListModel::Info)
            << "Shown" << (header.isEmpty() ? message : header + QStringLiteral(": ") + message);
        switch (kind) {
        case Error:   emit errorReported(message, header, action); break;
        case Warning: emit warningReported(message, header, action); break;
        case Info:    emit infoReported(message, header); break;
        case Done:    emit doneReported(message); break;
        }
    }

    QString m_onScreen;
    Page m_page = Browse;
    int  m_turns = 0;
    struct RightPress {
        QPointF global;
        qint64 at = 0;
    } m_rightPress;

public:
    static MainWindow &instance() {
        static MainWindow shell;
        return shell;
    }

signals:
    void errorReported(const QString &message, const QString &header, const QString &action);
    void infoReported(const QString &message, const QString &header);
    void doneReported(const QString &message);
    void warningReported(const QString &message, const QString &header, const QString &action);
    void navigateRequested(MainWindow::Page page);
    void historyStepRequested(int delta);

protected:
    bool eventFilter(QObject *watched, QEvent *event) override {
        if (event->type() == QEvent::Wheel) return turnList(watched, static_cast<QWheelEvent *>(event));
        // a menu or another window takes the focus but leaves the selection
        if (event->type() == QEvent::FocusOut && isText(watched)) {
            m_selectionOwner = static_cast<QQuickItem *>(watched);
            return false;
        }
        // Qt Quick takes a tap as touch, so no mouse press reaches the window
        const bool tap = event->type() == QEvent::TouchBegin;
        if ((event->type() != QEvent::MouseButtonPress && !tap) || !qobject_cast<QWindow *>(watched))
            return false;
        const auto *press = static_cast<QPointerEvent *>(event);
        if (press->points().isEmpty()) return false;
        if (!tap) {
            const auto *mouse = static_cast<QMouseEvent *>(event);
            if (mouse->button() == Qt::RightButton) {
                m_rightPress = {mouse->globalPosition(), QDateTime::currentMSecsSinceEpoch()};
                letPopupsClose(qobject_cast<QQuickWindow *>(watched));
            }
            if (mouse->button() == Qt::BackButton || mouse->button() == Qt::ForwardButton) {
                emit historyStepRequested(mouse->button() == Qt::ForwardButton ? 1 : -1);
                return true;
            }
        }
        auto *window = qobject_cast<QQuickWindow *>(watched);
        if (!window) return false;
        const QPointF at = press->points().first().scenePosition();
        if (QQuickItem *focus = window->activeFocusItem(); isText(focus)) {
            // a spin box hands the focus back to its field, so the box lets go, which keeps a typed number
            if (focus->parentItem() && focus->parentItem()->inherits("QQuickSpinBox")) focus = focus->parentItem();
            // a popup of its own, such as Browse's search history, keeps it typing
            if (!shows(focus, at) && !onPopup(window, at, focus)) focus->setFocus(false);
        }
        QQuickItem *owner = m_selectionOwner;
        if (owner && owner->window() == window && !owner->property("selectedText").toString().isEmpty()
            && !shows(owner, at) && !onPopup(window, at, owner))
            QMetaObject::invokeMethod(owner, "deselect");
        return false;
    }

private:
    static void letPopupsClose(QQuickWindow *window);
    static bool turnList(QObject *list, QWheelEvent *wheel);
    static bool isText(const QObject *object) {
        return object && (object->inherits("QQuickTextInput") || object->inherits("QQuickTextEdit"));
    }
    static bool shows(const QQuickItem *item, const QPointF &scenePos) {
        for (const QQuickItem *at = item; at; at = at->parentItem())
            if ((at == item || at->clip()) && !at->contains(at->mapFromScene(scenePos))) return false;
        return true;
    }
    // a press on a menu keeps the selection it acts on; the popup holding the text is no such menu
    static bool onPopup(QQuickWindow *window, const QPointF &scenePos, const QQuickItem *owner) {
        for (QQuickItem *layer : window->contentItem()->childItems())
            if (layer->inherits("QQuickOverlay"))
                for (QQuickItem *popup : layer->childItems())
                    if (popup->isVisible() && popup->inherits("QQuickPopupItem") && !popup->isAncestorOf(owner)
                        && popup->contains(popup->mapFromScene(scenePos)))
                        return true;
        return false;
    }

    QPointer<QQuickItem> m_selectionOwner;

    MainWindow() = default;
    MainWindow(const MainWindow&) = delete;
    MainWindow& operator=(const MainWindow&) = delete;
    ~MainWindow() = default;
};

DECLARE_QML_SINGLETON(MainWindow);
