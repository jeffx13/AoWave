#pragma once
#include <QException>
#include "app/logger.h"
#include "app/mainwindow.h"

class AppException : public QException
{
public:
    // what the user can do about it
    enum Cure { Retry, SignIn };

    AppException(const QString &message, const QString &header = QString(), Cure cure = Retry)
        : m_message(message), m_header(header), m_whatBuffer(message.toUtf8()), m_cure(cure) {}

    void raise() const override { throw *this; }
    QException* clone() const override { return new AppException(*this); }

    const char *what() const noexcept override {
        return m_whatBuffer.constData();
    }

    const QString &message() const { return m_message; }
    const QString &header() const { return m_header; }
    Cure cure() const { return m_cure; }

    void report(const QString &action = QString()) const {
        MainWindow::instance().reportError(m_message, m_header.isEmpty() ? QObject::tr("Error") : QObject::tr("%1 error").arg(m_header), action);
    }

    void log(const char *area) const {
        if (m_header.isEmpty()) logError() << area << m_message;
        else logError() << area << m_header + QLatin1Char(':') << m_message;
    }

private:
    QString m_message;
    QString m_header;
    QByteArray m_whatBuffer;
    Cure m_cure;
};
