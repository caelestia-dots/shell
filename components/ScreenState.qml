import Quickshell

PersistentProperties {
    required property ShellScreen modelData

    // Drawer visibilities
    property bool bar
    property bool osd
    property bool session
    property bool launcher
    property bool dashboard
    property bool utilities
    property bool sidebar
    property bool missionControl

    // Text typed before the launcher's search box existed
    property string launcherQuery

    // Dashboard state
    property int dashboardTab
    property date dashboardDate: new Date()
}
