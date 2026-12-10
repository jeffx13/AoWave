#pragma once
#include <mpv/client.h>
#include <QByteArray>
#include <QMap>
#include <QString>
#include <QUrl>
#include <chrono>
#include <condition_variable>
#include <cstring>
#include <future>
#include <mutex>
#include <string>
#include <stdexcept>
#include <thread>
#include <assert.h>

namespace Mpv
{
class Node : mpv_node
{
public:
    typedef Node *iterator;

    inline Node() noexcept
    {
        format = MPV_FORMAT_NONE;
    }

    inline Node(Node &&other) noexcept
    {
        format = other.format;
        u = other.u;
        other.format = MPV_FORMAT_NONE;
    }

    inline Node(bool v) noexcept
    {
        format = MPV_FORMAT_FLAG;
        u.flag = v;
    }

    inline Node(int64_t v) noexcept
    {
        format = MPV_FORMAT_INT64;
        u.int64 = v;
    }

    inline Node(double v) noexcept
    {
        format = MPV_FORMAT_DOUBLE;
        u.double_ = v;
    }

    inline Node(const char *v) noexcept
    {
        format = MPV_FORMAT_STRING;
        u.string = const_cast<char*>(v);
    }

    inline mpv_format type() const noexcept
    {
        return format;
    }

    inline operator bool() const noexcept
    {
        assert(format == MPV_FORMAT_FLAG);
        return u.flag;
    }

    inline operator int64_t() const noexcept
    {
        assert(format == MPV_FORMAT_INT64);
        return u.int64;
    }

    inline operator double() const noexcept
    {
        assert(format == MPV_FORMAT_DOUBLE);
        return u.double_;
    }

    inline operator const char*() const noexcept
    {
        assert(format == MPV_FORMAT_STRING);
        return u.string;
    }

    inline iterator begin() const noexcept
    {
        assert(format == MPV_FORMAT_NODE_ARRAY);
        return static_cast<Node *>(&u.list->values[0]);
    }

    inline iterator end() const noexcept
    {
        assert(format == MPV_FORMAT_NODE_ARRAY);
        return static_cast<Node *>(&u.list->values[u.list->num]);
    }

    inline const Node &operator[](const char *key) const
    {
        assert(format == MPV_FORMAT_NODE_MAP);
        for (int i = 0; i < u.list->num; i++)
        {
            if (std::strcmp(key, u.list->keys[i]) == 0)
            {
                return static_cast<Node *>(u.list->values)[i];
            }
        }
        throw std::runtime_error("Mpv::NodeMap::operator[]: key does not exist!");
    }

    inline const mpv_node_list *list() const noexcept
    {
        assert(format == MPV_FORMAT_NODE_ARRAY || format == MPV_FORMAT_NODE_MAP);
        return u.list;
    }
};

struct Terminations
{
    std::mutex mutex;
    std::condition_variable done;
    int running = 0;
};

inline Terminations &terminations() noexcept
{
    // never destroyed: a shutdown still running at exit touches it
    static Terminations *all = new Terminations;
    return *all;
}

// off the GUI thread, where wasapi's CoUninitialize crashes Qt at exit, and waited on at most wait:
// mpv's shutdown waits out any DNS lookup its curl thread began, however long Windows takes on it
inline void terminate(mpv_handle *handle, std::chrono::milliseconds wait = std::chrono::seconds(1)) noexcept
{
    if (!handle) return;
    Terminations &all = terminations();
    {
        const std::lock_guard lock(all.mutex);
        ++all.running;
    }
    std::promise<void> ended;
    const std::future<void> end = ended.get_future();
    std::thread([handle, &all, ended = std::move(ended)]() mutable {
        mpv_terminate_destroy(handle);
        ended.set_value();
        const std::lock_guard lock(all.mutex);
        --all.running;
        all.done.notify_all();
    }).detach();
    end.wait_for(wait);
}

// whether every mpv handed to terminate() is gone, after waiting up to wait for the rest
inline bool waitForTerminations(std::chrono::milliseconds wait) noexcept
{
    Terminations &all = terminations();
    std::unique_lock lock(all.mutex);
    return all.done.wait_for(lock, wait, [&all] { return all.running == 0; });
}

// toString() decodes %20, and mpv rejects a raw space in a link
inline QByteArray target(const QUrl &url)
{
    if (url.scheme() == QLatin1String("https") || url.scheme() == QLatin1String("http")) return url.toEncoded();
    return (url.isLocalFile() ? url.toLocalFile() : url.toString()).toUtf8();
}

// set one by one: a joined list splits at "KHTML, like Gecko"
inline void applyHttpHeaders(mpv_handle *mpv, const QMap<QString, QString> &headers)
{
    for (auto it = headers.constBegin(); it != headers.constEnd(); ++it) {
        const QString key = it.key().toLower();
        const QByteArray value = it.value().toUtf8();
        // a line break in a site's header would start another header of its choosing
        if (key.contains(QLatin1Char('\n')) || key.contains(QLatin1Char('\r')) || value.contains('\n') || value.contains('\r'))
            continue;
        if (key == QLatin1String("user-agent"))
            mpv_set_property_string(mpv, "user-agent", value.constData());
        else if (key == QLatin1String("referrer") || key == QLatin1String("referer"))
            mpv_set_property_string(mpv, "referrer", value.constData());
        const QByteArray line = it.key().toUtf8() + ": " + value;
        const char *append[] = {"change-list", "http-header-fields", "append", line.constData(), nullptr};
        mpv_command(mpv, append);
    }
}

class Handle
{
private:
    mpv_handle *m_handle = nullptr;

public:
    inline mpv_handle *raw() const noexcept
    {
        return m_handle;
    }

    inline Handle() noexcept
    {
        m_handle = mpv_create();
    }

    inline ~Handle() noexcept
    {
        mpv_set_wakeup_callback(m_handle, nullptr, nullptr);
        terminate(m_handle);
    }

    inline int initialize() const noexcept
    {
        return mpv_initialize(m_handle);
    }

    inline int set_option(const char *name, const Node& data) const noexcept
    {
        return mpv_set_option(m_handle, name, MPV_FORMAT_NODE, const_cast<Node*>(&data));
    }

    inline int command_async(const char **args, uint64_t reply = 0) const noexcept
    {
        return mpv_command_async(m_handle, reply, args);
    }

    inline int command(const char **args) const noexcept
    {
        return mpv_command(m_handle, args);
    }

    inline int set_property_async(const char *name, const Node& data) const noexcept
    {
        return mpv_set_property_async(m_handle, 0, name, MPV_FORMAT_NODE, const_cast<Node*>(&data));
    }

    inline int set_property(const char *name, const Node& data) const noexcept
    {
        return mpv_set_property(m_handle, name, MPV_FORMAT_NODE, const_cast<Node*>(&data));
    }

    inline bool get_int64(const char *name, int64_t &out) const noexcept
    {
        return mpv_get_property(m_handle, name, MPV_FORMAT_INT64, &out) >= 0;
    }

    inline bool get_double(const char *name, double &out) const noexcept
    {
        return mpv_get_property(m_handle, name, MPV_FORMAT_DOUBLE, &out) >= 0;
    }

    inline std::string get_string(const char *name) const
    {
        char *value = mpv_get_property_string(m_handle, name);
        std::string out = value ? value : "";
        mpv_free(value);
        return out;
    }

    inline int command_ret(const char **args, mpv_node *result) const noexcept
    {
        return mpv_command_ret(m_handle, args, result);
    }

    inline int observe_property(uint64_t id, const char *name) const noexcept
    {
        return mpv_observe_property(m_handle, id, name, MPV_FORMAT_NODE);
    }

    inline const mpv_event *wait_event(double timeout = 0) const noexcept
    {
        return mpv_wait_event(m_handle, timeout);
    }

    inline void set_wakeup_callback(void (*callback)(void *userdata), void *userdata) const noexcept
    {
        mpv_set_wakeup_callback(m_handle, callback, userdata);
    }

    inline int request_log_messages(const char *min_level) const noexcept
    {
        return mpv_request_log_messages(m_handle, min_level);
    }
};
}
