pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import qs.services

Singleton {
    property var registry: new Map()

    function register(target: string, handler: Handler): void {
        registry.set(target, handler);
    }

    function unregister(target: string): void {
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

    component Handler: IpcHandler {
        Component.onCompleted: InternalIpc.register(target, this)
        Component.onDestruction: InternalIpc.unregister(target)
    }
}
