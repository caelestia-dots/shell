import Quickshell
import qs.components

PersistentProperties {
    id: root

    required property ShellScreen modelData

    // Drawer visibilities
    property bool bar
    property bool osd
    property bool session
    property bool launcher
    property bool dashboard
    property bool utilities
    property bool sidebar

    readonly property LauncherNavigation navigation: LauncherNavigation {
        opened: root.launcher
    }

    // Dashboard state
    property int dashboardTab
    property date dashboardDate: new Date()
}
