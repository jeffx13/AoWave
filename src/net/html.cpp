#include "net/html.h"
#include <QRegularExpression>
#include <QJSEngine>
#include <QJSValue>
#include <chrono>
#include <condition_variable>
#include <mutex>
#include <thread>

namespace {

QString take(xmlChar *text) {
    if (!text) return {};
    const QString out = QString::fromUtf8(reinterpret_cast<const char *>(text));
    xmlFree(text);
    return out;
}

struct XPathResult {
    XPathResult(const std::shared_ptr<xmlXPathContext> &context, xmlNodePtr node, const QString &xpath) {
        if (!context || !node) return;
        context->node = node;
        const QByteArray expr = xpath.toUtf8();
        m_object = xmlXPathEvalExpression(reinterpret_cast<const xmlChar *>(expr.constData()), context.get());
    }
    ~XPathResult() { if (m_object) xmlXPathFreeObject(m_object); }
    XPathResult(const XPathResult &) = delete;
    XPathResult &operator=(const XPathResult &) = delete;

    int size() const { return nodes() ? nodes()->nodeNr : 0; }
    xmlNodePtr at(int i) const { return nodes()->nodeTab[i]; }

private:
    xmlNodeSetPtr nodes() const { return m_object ? m_object->nodesetval : nullptr; }
    xmlXPathObjectPtr m_object = nullptr;
};

}

Html::Html(const QString &html) {
    LIBXML_TEST_VERSION

    const QByteArray bytes = html.toUtf8();
    xmlDocPtr doc = htmlReadMemory(bytes.constData(), bytes.size(), nullptr, "UTF-8",
                                   HTML_PARSE_RECOVER | HTML_PARSE_NOERROR | HTML_PARSE_NOWARNING);
    if (!doc) return;

    xmlXPathContextPtr context = xmlXPathNewContext(doc);
    if (!context) { xmlFreeDoc(doc); return; }

    auto owner = std::shared_ptr<xmlXPathContext>(context, [](xmlXPathContextPtr c) {
        xmlDocPtr owned = c->doc;
        xmlXPathFreeContext(c);
        xmlFreeDoc(owned);
    });
    m_root = Node(std::move(owner), xmlDocGetRootElement(doc));
}

QVector<Html::Node> Html::Node::select(const QString &xpath) const {
    const XPathResult result(m_context, m_node, xpath);
    QVector<Node> nodes;
    nodes.reserve(result.size());
    for (int i = 0; i < result.size(); ++i)
        nodes.emplaceBack(m_context, result.at(i));
    return nodes;
}

Html::Node Html::Node::selectFirst(const QString &xpath) const {
    const XPathResult result(m_context, m_node, xpath);
    return result.size() > 0 ? Node(m_context, result.at(0)) : Node();
}

QString Html::Node::text() const {
    return m_node ? take(xmlNodeGetContent(m_node)) : QString();
}

QString Html::Node::attr(const QString &name) const {
    if (!m_node) return {};
    const QByteArray utf8 = name.toUtf8();
    return take(xmlGetProp(m_node, reinterpret_cast<const xmlChar *>(utf8.constData())));
}

static QString entityText(const QString &name) {
    thread_local QHash<QString, QString> known;
    auto it = known.find(name);
    if (it == known.end()) {
        const QString entity = QLatin1Char('&') + name + QLatin1Char(';');
        const QString text = Html::parse(QStringLiteral("<p>x") + entity).selectFirst(QStringLiteral("//p")).text().mid(1);
        it = known.insert(name, text == entity ? QString() : text);
    }
    return *it;
}

QString Html::decoded(const QString &text) {
    static const QRegularExpression entity(
        QStringLiteral("&(?:#(x?)([0-9a-f]{1,7});|([a-z][a-z0-9]*);|(nbsp|amp|lt|gt|quot)(?![a-z0-9]))"),
        QRegularExpression::CaseInsensitiveOption);
    QString out;
    qsizetype from = 0;
    for (auto it = entity.globalMatch(text); it.hasNext();) {
        const auto match = it.next();
        QString meant;
        if (match.hasCaptured(2)) {
            const char32_t code = match.captured(2).toUInt(nullptr, match.captured(1).isEmpty() ? 10 : 16);
            if (code > 0 && code <= 0x10FFFF && !QChar::isSurrogate(code)) meant = QString::fromUcs4(&code, 1);
        } else {
            const QString name = match.captured(match.lastCapturedIndex());
            meant = entityText(name);
            if (meant.isEmpty()) meant = entityText(name.toLower());
        }
        if (meant.isEmpty()) continue;
        out += QStringView(text).mid(from, match.capturedStart() - from) + meant;
        from = match.capturedEnd();
    }
    out += QStringView(text).mid(from);
    // a character the site cut in half, and what draws nothing
    static const QRegularExpression unseen(QStringLiteral("[\\x00-\\x08\\x0e-\\x1f\\x7f-\\x9f\\x{200b}\\x{feff}\\x{fffd}]"));
    // a no-break space would hold a long line together
    return out.remove(unseen).replace(QChar::Nbsp, QLatin1Char(' '));
}

QString Js::unpack(const QString &html) {
    static QRegularExpression re{R"((eval\(function\(p,a,c,k,e,d\).*?\))\s*<\/script>)"};
    QRegularExpressionMatch packedMatch = re.match(html);
    if (!packedMatch.hasMatch()) return {};
    QString packed = packedMatch.captured(1);

    static const QString kJs = QStringLiteral(
        "function unPack(c){function i(a){try{var t=0,o=-1,d='';for(var e=0;e<a.length;e++){if(a[e].indexOf('{')!=-1)t++;if(a[e].indexOf('}')!=-1)t--;if(o!=t){o=t;d='';while(o>0){d+='\\t';o--;}o=t;}a[e]=d+a[e];}}finally{t=null;o=null;d=null;}return a;}var e={eval:function(x){c=x;},window:{},document:{}};eval('with(e){'+c+'}');c=(c+'').replace(/;/g,';\\n').replace(/{/g,'\\n{\\n').replace(/}/g,'\\n}\\n').replace(/\\n;\\n/g,';\\n').replace(/\\n\\n/g,'\\n');c=c.split('\\n');c=i(c);c=c.join('\\n');return c;}"
    );
    // one a call, as a kept one costs megabytes and would be destroyed under the loader lock
    QJSEngine engine;
    engine.installExtensions(QJSEngine::ConsoleExtension);
    QJSValue unpacker = engine.evaluate(kJs + QStringLiteral("\nunPack"));
    if (!unpacker.isCallable()) return {};
    std::mutex mutex;
    std::condition_variable finished;
    bool done = false;
    std::thread watchdog([&, budget = Js::unpackBudget] {
        std::unique_lock lock(mutex);
        if (!finished.wait_for(lock, budget, [&] { return done; })) engine.setInterrupted(true);
    });
    const QJSValue result = unpacker.call(QJSValueList{engine.toScriptValue(packed)});
    {
        std::lock_guard lock(mutex);
        done = true;
    }
    finished.notify_one();
    watchdog.join();
    if (result.isError()) return {};
    return result.toString();
}
