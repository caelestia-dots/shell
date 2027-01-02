pragma Singleton

import Quickshell
import qs.modules.launcher.services

Singleton {
    readonly property var all: [Emojis.source, Kaomoji.source, Symbols.source]
}
