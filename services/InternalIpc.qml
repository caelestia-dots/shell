pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import qs.services

Singleton {
    property var registry: new Map()

    function register(target: string, handler: Handler): void {
        if (registry.has(target)) {
            console.warn(lc, `Attempted to register handler for target "${target}" with an existing handler`);
            return;
        }
        registry.set(target, handler);
    }

    function unregister(target: string, handler: Handler): void {
        if (registry.get(target) !== handler) {
            console.warn(lc, `Attempted to unregister handler for target "${target}" that is not the registered handler`);
            return;
        }
        registry.delete(target);
    }

    function call(target: string, method: string, args: list<string>): bool {
        const handler = registry.get(target);
        if (!handler)
            return false;
        const func = handler[method];
        if (!func)
            return false;
        func(...args);
        return true;
    }

    LoggingCategory {
        id: lc

        name: "caelestia.internalipc"
        defaultLogLevel: LoggingCategory.Info
    }

    component Handler: IpcHandler {
        Component.onCompleted: InternalIpc.register(target, this)
        Component.onDestruction: InternalIpc.unregister(target, this)
    }
}
