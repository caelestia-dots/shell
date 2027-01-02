pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Services.Pam
import Caelestia.Config
import Caelestia.Services

Scope {
    id: root

    enum PamState {
        None,
        Error,
        MaxTries,
        Failed
    }

    required property WlSessionLock lock

    readonly property alias passwd: passwd
    readonly property alias fprint: fprint
    readonly property alias face: face

    // Name of both the PAM config in assets/pam.d and the provider's executable
    readonly property string faceAuthProvider: {
        switch (GlobalConfig.lock.faceAuthProvider) {
        case FaceAuthProvider.Visage:
            return "visage";
        case FaceAuthProvider.Howdy:
        default:
            return "howdy";
        }
    }

    property string lockMessage
    property string passwordErrorMessage: ""
    property int state
    property string buffer

    signal flashMsg

    function handleKey(event: KeyEvent): void {
        if (passwd.active)
            return;

        // Trigger face auth on enter while empty buffer
        if (face.canAttempt && !face.active && (event.key === Qt.Key_Enter || event.key === Qt.Key_Return) && buffer.length === 0)
            return face.start(); // Gate on active so double enter still allows empty password

        if (state === Pam.MaxTries)
            return;

        // Abort face auth on pwd input
        if (face.active)
            face.abort();

        if (event.key === Qt.Key_Enter || event.key === Qt.Key_Return) {
            lockMessage = "";
            passwd.start();
        } else if ((event.key === Qt.Key_Backspace || event.key === Qt.Key_U) && (event.modifiers & Qt.ControlModifier)) {
            buffer = "";
        } else if (event.key === Qt.Key_Backspace) {
            buffer = buffer.slice(0, -1);
        } else if (/^[^\x00-\x1F\x7F-\x9F]+$/.test(event.text)) {
            // Allow anything except control characters
            buffer += event.text;
        }
    }

    function restartFprint(): void {
        fprint.reset();
        if (fprint.canAttempt)
            fprint.start();
        else
            fprint.abort();
    }

    function clearTransientState(): void {
        for (const obj of [root, fprint, face])
            if (obj.state !== Pam.MaxTries)
                obj.state = Pam.None;
    }

    PamContext {
        id: passwd

        config: "passwd"
        configDirectory: Quickshell.shellPath("assets/pam.d")

        // Non-prompt messages, e.g. pam_faillock's lockout notice. They are localised, so don't match on the text
        onPamMessage: {
            if (!responseRequired && message)
                root.lockMessage = root.lockMessage ? `${root.lockMessage}\n${message}` : message;
        }

        onResponseRequiredChanged: {
            if (!responseRequired)
                return;

            respond(root.buffer);
            root.buffer = "";
        }

        onCompleted: res => {
            if (res === PamResult.Success)
                return SessionManager.unlockRequested();

            root.clearTransientState();

            if (res === PamResult.Error)
                root.state = Pam.Error;
            else if (res === PamResult.MaxTries)
                root.state = Pam.MaxTries;
            else if (res === PamResult.Failed)
                root.state = Pam.Failed;

            root.flashMsg();
            pwdStateReset.restart();
        }

        onActiveChanged: {
            if (active)
                root.passwordErrorMessage = "";
        }

        onError: error => {
            root.passwordErrorMessage = PamError.toString(error);
        }
    }

    Timer {
        id: pwdStateReset

        interval: 4000
        onTriggered: {
            if (root.state !== Pam.MaxTries)
                root.state = Pam.None;
        }
    }

    ManualPamContext {
        id: fprint

        config: "fprint"
        availCommand: ["sh", "-c", "fprintd-list $USER"]
        retryOnFail: true
        enabled: GlobalConfig.lock.enableFprint
        maxTries: GlobalConfig.lock.maxFprintTries
        onAvailProcExited: root.restartFprint()
    }

    ManualPamContext {
        id: face

        config: root.faceAuthProvider
        availCommand: ["sh", "-c", `command -v ${root.faceAuthProvider}`]
        enabled: GlobalConfig.lock.enableFaceAuth
        maxTries: GlobalConfig.lock.maxFaceAuthTries
    }

    Connections {
        function onResumed(): void {
            if (fprint.canAttempt && !fprint.active)
                fprint.start();
            if (face.canAttempt && !face.active && GlobalConfig.lock.triggerFaceAuthOnWake)
                face.start();
        }

        target: SessionManager
    }

    Connections {
        function onSecureChanged(): void {
            if (root.lock.secure) {
                fprint.checkAvailable();
                face.checkAvailable();
                fprint.reset();
                face.reset();
                root.buffer = "";
                root.state = Pam.None;
                root.lockMessage = "";
            }
        }

        function onUnlock(): void {
            fprint.abort();
            face.abort();
            passwd.abort();
        }

        target: root.lock
    }

    Connections {
        function onEnableFprintChanged(): void {
            root.restartFprint();
        }

        function onEnableFaceAuthChanged(): void {
            if (!GlobalConfig.lock.enableFaceAuth && face.active)
                face.abort();
            else if (root.lock.secure)
                face.checkAvailable();
        }

        function onFaceAuthProviderChanged(): void {
            if (face.active)
                face.abort();
            if (root.lock.secure)
                face.checkAvailable();
        }

        target: GlobalConfig.lock
    }

    component ManualPamContext: Scope {
        id: ctx

        required property bool enabled
        required property int maxTries
        property alias config: pam.config
        property alias availCommand: availProc.command
        property bool retryOnFail

        property bool available
        property int tries
        property int errorTries
        property int state
        readonly property bool canAttempt: available && enabled && root.lock.secure && tries < maxTries

        readonly property alias active: pam.active
        property string message: ""
        property string errorMessage: ""

        signal availProcExited(code: int)

        function checkAvailable(): void {
            availProc.running = true;
        }

        function start(): void {
            pam.start();
        }

        function abort(): void {
            errorRetry.stop();
            pam.abort();
        }

        function reset(): void {
            tries = 0;
            errorTries = 0;
            state = Pam.None;
        }

        PamContext {
            id: pam

            configDirectory: Quickshell.shellPath("assets/pam.d")

            onCompleted: res => {
                if (!ctx.available)
                    return;

                if (res === PamResult.Success)
                    return SessionManager.unlockRequested();

                root.clearTransientState();

                if (res === PamResult.Error) {
                    if (ctx.retryOnFail) {
                        errorRetry.restart();
                        return;
                    }
                    ctx.state = Pam.Error;
                    ctx.errorTries++;
                    if (ctx.errorTries < 5)
                        errorRetry.restart();
                } else if (res === PamResult.MaxTries || res === PamResult.Failed) {
                    ctx.tries++;
                    if (ctx.tries < ctx.maxTries) {
                        ctx.state = Pam.Failed;
                        if (ctx.retryOnFail)
                            errorRetry.restart();
                    } else {
                        ctx.state = Pam.MaxTries;
                    }
                }

                root.flashMsg();
                stateReset.restart();
            }

            onActiveChanged: {
                if (active) {
                    ctx.message = "";
                    ctx.errorMessage = "";
                }
            }

            onPamMessage: {
                if (!responseRequired && message)
                    ctx.message = ctx.message ? `${ctx.message}\n${message}` : message;
            }

            onError: error => {
                ctx.errorMessage = PamError.toString(error);
            }
        }

        Timer {
            id: errorRetry

            interval: 300
            onTriggered: {
                if (ctx.canAttempt && !pam.active)
                    pam.start();
            }
        }

        Timer {
            id: stateReset

            interval: 4000
            onTriggered: {
                if (ctx.state !== Pam.MaxTries)
                    ctx.state = Pam.None;
                ctx.errorTries = 0;
            }
        }

        Process {
            id: availProc

            onExited: code => {
                ctx.available = code === 0;
                ctx.availProcExited(code);
            }
        }
    }
}
