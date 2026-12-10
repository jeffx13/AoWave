#pragma once
#include <libxml/HTMLparser.h>
#include <libxml/xpath.h>
#include <QString>
#include <QVector>
#include <chrono>
#include <memory>

class Html {
public:
    class Node {
    public:
        Node() = default;
        Node(std::shared_ptr<xmlXPathContext> context, xmlNodePtr node)
            : m_context(std::move(context)), m_node(node) {}

        QVector<Node> select(const QString &xpath) const;
        Node selectFirst(const QString &xpath) const;
        QString text() const;
        QString attr(const QString &name) const;

        explicit operator bool() const { return m_node != nullptr; }

    private:
        std::shared_ptr<xmlXPathContext> m_context;
        xmlNodePtr m_node = nullptr;
    };

    static Html parse(const QString &html) { return Html(html); }
    // a site's text with its entities read (&amp; &#39;), also in capitals or without the semicolon
    static QString decoded(const QString &text);
    static QString plain(const QString &text) { return decoded(text).simplified(); }
    static QString fromPlainText(const QString &text) {
        return decoded(text).trimmed().toHtmlEscaped().replace(QLatin1Char('\n'), QLatin1String("<br>"));
    }

    QVector<Node> select(const QString &xpath) const { return m_root.select(xpath); }
    Node selectFirst(const QString &xpath) const { return m_root.selectFirst(xpath); }
    explicit operator bool() const { return bool(m_root); }

private:
    explicit Html(const QString &html);
    Node m_root;
};

namespace Js {

// how long a packed script may run before it is stopped; tests shorten it
inline std::chrono::milliseconds unpackBudget{5000};

QString unpack(const QString &html);

}
