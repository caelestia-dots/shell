import Quickshell
import Quickshell.Bluetooth
import qs.modules.nexus

NavigationState {
    property ShellScreen screen
    property bool isWindow
    property bool animatingContainer
    property bool searchOpen
    property string searchText

    property string selectedWallpaperCategory
    property BluetoothDevice selectedBtDevice
    property DesktopEntry selectedApp
    property int editingVpnIndex: -1
    property string selectedNetworkSsid
    property string selectedEthernetInterface
    property bool networkDetailsFromSaved

    signal close

    pageCount: Math.min(PageRegistry.pages.length, PageCompRegistry.pageComps.length)
}
