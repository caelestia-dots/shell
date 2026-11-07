#include "hyprextras.hpp"

#include <qdir.h>
#include <qjsonarray.h>
#include <qlocalsocket.h>
#include <qloggingcategory.h>
#include <qqmlengine.h>
#include <qsharedpointer.h>
#include <qvariant.h>

#include "hyprdevices.hpp"

namespace {

Q_LOGGING_CATEGORY(lcHypr, "caelestia.services.hypr", QtInfoMsg)

} // namespace

namespace caelestia::shell::services::hypr {

using Qt::StringLiterals::operator""_s;

HyprExtras::HyprExtras(QObject* parent)
    : QObject(parent)
    , m_socket(nullptr)
    , m_socketValid(false)
    , m_devices(new HyprDevices(this)) {
    const auto his = qEnvironmentVariable("HYPRLAND_INSTANCE_SIGNATURE");
    if (his.isEmpty()) {
        qCWarning(lcHypr) << "$HYPRLAND_INSTANCE_SIGNATURE is unset. Unable to connect to Hyprland socket.";
        return;
    }

    auto hyprDir = u"%1/hypr/%2"_s.arg(qEnvironmentVariable("XDG_RUNTIME_DIR"), his);
    if (!QDir(hyprDir).exists()) {
        hyprDir = u"/tmp/hypr/"_s + his;

        if (!QDir(hyprDir).exists()) {
            qCWarning(lcHypr) << "Hyprland socket directory does not exist. Unable to connect to Hyprland socket.";
            return;
        }
    }

    m_requestSocket = hyprDir + u"/.socket.sock"_s;
    m_eventSocket = hyprDir + u"/.socket2.sock"_s;

    refreshOptions();
    refreshDevices();

    m_socket = new QLocalSocket(this);

    QObject::connect(m_socket, &QLocalSocket::errorOccurred, this, &HyprExtras::socketError);
    QObject::connect(m_socket, &QLocalSocket::stateChanged, this, &HyprExtras::socketStateChanged);
    QObject::connect(m_socket, &QLocalSocket::readyRead, this, &HyprExtras::readEvent);

    m_socket->connectToServer(m_eventSocket, QLocalSocket::ReadOnly);
}

QVariantHash HyprExtras::options() const {
    return m_options;
}

HyprDevices* HyprExtras::devices() const {
    return m_devices;
}

void HyprExtras::message(const QString& message) {
    if (message.isEmpty())
        return;

    makeRequest(message, [](bool success, const QByteArray& res) {
        if (!success)
            qCWarning(lcHypr) << "message: request error:" << QString::fromUtf8(res);
    });
}

void HyprExtras::batchMessage(const QStringList& messages) {
    if (messages.isEmpty())
        return;

    makeRequest(u"[[BATCH]]"_s + messages.join(u";"_s), [](bool success, const QByteArray& res) {
        if (!success)
            qCWarning(lcHypr) << "batchMessage: request error:" << QString::fromUtf8(res);
    });
}

void HyprExtras::batchRequest(const QStringList& requests, const QJSValue& callback) {
    if (requests.isEmpty())
        return;

    makeRequest(u"[[BATCH]]"_s + requests.join(u';'), [callback, this](bool success, const QByteArray& res) {
        if (!success) {
            qCWarning(lcHypr) << "batchRequest: request error:" << QString::fromUtf8(res);
            return;
        }

        auto* const engine = qmlEngine(this);
        if (!engine)
            return;

        QJSValueList args;
        const auto replies = QString::fromUtf8(res.trimmed()).split(u"\n\n\n"_s);
        for (const auto& reply : replies) {
            QJsonParseError err{};
            const auto doc = QJsonDocument::fromJson(reply.toUtf8(), &err);
            args << (err.error == QJsonParseError::NoError ? engine->toScriptValue(doc.toVariant())
                                                           : engine->toScriptValue(reply));
        }

        callback.call(args);
    });
}

void HyprExtras::applyOptions(const QVariantHash& options) {
    if (options.isEmpty())
        return;

    QString request;
    request.reserve(12 + options.size() * 40);
    request += u"[[BATCH]]"_s;
    for (auto it = options.constBegin(); it != options.constEnd(); ++it) {
        const auto parts = it.key().split(u':');
        request += u"eval hl.config({ "_s + parts.join(u" = { "_s) + u" = "_s + it.value().toString() +
                   u" }"_s.repeated(parts.size() - 1) + u" });"_s;
    }

    makeRequest(request, [this](bool success, const QByteArray& res) {
        if (success)
            refreshOptions();
        else
            qCWarning(lcHypr) << "applyOptions: request error" << QString::fromUtf8(res);
    });
}

void HyprExtras::refreshOptions() {
    makeSingleRequestJson(m_optionsRefresh, u"descriptions"_s, [this](bool success, const QJsonDocument& response) {
        if (!success)
            return;

        const auto options = response.array();
        bool dirty = false;

        for (const auto& o : std::as_const(options)) {
            const auto obj = o.toObject();
            const auto key = obj.value(u"value").toString();
            const auto value = obj.value(u"data").toObject().value(u"current").toVariant();
            if (m_options.value(key) != value) {
                dirty = true;
                m_options.insert(key, value);
            }
        }

        if (dirty)
            emit optionsChanged();
    });
}

void HyprExtras::refreshDevices() {
    makeSingleRequestJson(m_devicesRefresh, u"devices"_s, [this](bool success, const QJsonDocument& response) {
        if (success)
            m_devices->updateLastIpcObject(response.object());
    });
}

void HyprExtras::cursorPosition(const QJSValue& callback) {
    makeRequestJson(u"cursorpos"_s, [callback, this](bool success, const QJsonDocument& response) {
        if (!success)
            return;
        if (auto* const engine = qmlEngine(this))
            callback.call({ engine->toScriptValue(response.object()) });
    });
}

void HyprExtras::windowProps(const QString& address, const QStringList& props, const QJSValue& callback) {
    if (address.isEmpty() || props.isEmpty())
        return;

    QStringList requests;
    requests.reserve(props.size());
    for (const auto& prop : props)
        requests << u"j/getprop address:%1 %2"_s.arg(address.startsWith(u"0x") ? address : u"0x"_s + address, prop);

    makeRequest(u"[[BATCH]]"_s + requests.join(u';'), [callback, this](bool success, const QByteArray& res) {
        if (!success)
            return;

        QVariantMap values;
        const auto chunks = res.split('\n');
        for (const auto& chunk : chunks) {
            if (chunk.isEmpty())
                continue;

            const auto obj = QJsonDocument::fromJson(chunk).object();
            for (auto it = obj.constBegin(); it != obj.constEnd(); ++it)
                values.insert(it.key(), it.value().toVariant());
        }

        if (auto* const engine = qmlEngine(this))
            callback.call({ engine->toScriptValue(values) });
    });
}

void HyprExtras::socketError(QLocalSocket::LocalSocketError error) const {
    if (!m_socketValid)
        qCWarning(lcHypr) << "socketError: unable to connect to Hyprland event socket:" << error;
    else
        qCWarning(lcHypr) << "socketError: Hyprland event socket error:" << error;
}

void HyprExtras::socketStateChanged(QLocalSocket::LocalSocketState state) {
    if (state == QLocalSocket::UnconnectedState && m_socketValid)
        qCWarning(lcHypr) << "socketStateChanged: Hyprland event socket disconnected.";

    m_socketValid = state == QLocalSocket::ConnectedState;
}

void HyprExtras::readEvent() {
    while (true) {
        auto rawEvent = m_socket->readLine();
        if (rawEvent.isEmpty())
            break;

        rawEvent.truncate(rawEvent.length() - 1); // Remove trailing \n
        const auto sep = rawEvent.indexOf(">>");
        if (sep < 0) {
            qCWarning(lcHypr) << "readEvent: malformed event (no >> separator):" << rawEvent;
            continue;
        }

        handleEvent(QString::fromUtf8(QByteArrayView(rawEvent.data(), sep)));
    }
}

void HyprExtras::handleEvent(const QString& event) {
    if (event == u"configreloaded")
        refreshOptions();
    else if (event == u"activelayout")
        refreshDevices();
}

void HyprExtras::makeSingleRequestJson(
    SocketState& state, const QString& request, const std::function<void(bool, QJsonDocument)>& callback) {
    if (state.socket)
        state.socket->deleteLater();

    ++state.generation;
    const auto generation = state.generation;

    state.socket = makeRequestJson(request, [&state, generation, callback](bool success, const QJsonDocument& res) {
        if (generation == state.generation)
            callback(success, res);
    });
}

HyprExtras::SocketPtr HyprExtras::makeRequestJson(
    const QString& request, const std::function<void(bool, QJsonDocument)>& callback) {
    return makeRequest(u"j/"_s + request, [callback](bool success, const QByteArray& response) {
        QJsonParseError err{};
        const auto doc = QJsonDocument::fromJson(response, &err);
        callback(success && err.error == QJsonParseError::NoError, doc);
    });
}

HyprExtras::SocketPtr HyprExtras::makeRequest(
    const QString& request, const std::function<void(bool, QByteArray)>& callback) {
    if (m_requestSocket.isEmpty())
        return {};

    auto* const socket = new QLocalSocket(this);
    const auto buffer = QSharedPointer<QByteArray>::create();

    QObject::connect(socket, &QLocalSocket::connected, this, [socket, request] {
        socket->write(request.toUtf8());
        socket->flush();
    });

    QObject::connect(socket, &QLocalSocket::readyRead, this, [socket, buffer] {
        buffer->append(socket->readAll());
    });

    // Hyprland closes the socket once the full response is written
    QObject::connect(socket, &QLocalSocket::errorOccurred, this, [=](QLocalSocket::LocalSocketError err) {
        if (err == QLocalSocket::PeerClosedError) {
            buffer->append(socket->readAll());
            callback(true, std::move(*buffer));
        } else {
            qCWarning(lcHypr) << "makeRequest: error making request:" << err << "| request:" << request;
            callback(false, {});
        }
        socket->deleteLater();
    });

    socket->connectToServer(m_requestSocket);

    return socket;
}

} // namespace caelestia::shell::services::hypr
