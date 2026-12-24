pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import Caelestia
import Caelestia.I18n
import qs.services

Singleton {
    id: root

    // Not just "Hotspot" so we never touch a profile the user made
    readonly property string connectionName: "caelestia-hotspot"

    // Prefer an unused adapter so an existing Wi-Fi connection isn't dropped
    readonly property var adapter: {
        const ifaces = Nmcli.wirelessInterfaces.filter(i => i.state !== "unmanaged" && i.state !== "unavailable");
        return ifaces.find(i => i.connection === connectionName) ?? ifaces.find(i => i.state === "disconnected") ?? ifaces[0] ?? null;
    }
    readonly property bool available: Nmcli.wifiEnabled && adapter !== null
    readonly property bool active: adapter?.connection === connectionName && Nmcli.isConnectedState(adapter.state)
    readonly property bool dropsWifi: !active && Nmcli.isConnectedState(adapter?.state ?? "")
    property bool busy

    // Settings, read from the NetworkManager profile
    property bool profileExists
    property string ssid
    property string password
    property bool use5GHz

    // Refreshed on demand by the UI via refresh()
    property bool noInternet
    property list<var> clients: [] // { mac, ip, name }

    function toggle(): void {
        const wasActive = active;
        const callback = result => {
            if (!result.success)
                Toaster.toast(wasActive ? Tr.tr("Failed to stop hotspot") : Tr.tr("Failed to start hotspot"), errorMessage(result), "wifi_tethering_error");
        };

        if (wasActive)
            run([["connection", "down", connectionName]], callback);
        else
            start(callback);
    }

    function start(callback: var): void {
        const iface = adapter?.device ?? "";
        if (profileExists)
            run([["connection", "modify", connectionName, "connection.interface-name", iface], ["connection", "up", connectionName]], callback);
        else
            // NetworkManager picks a name and password
            run([["device", "wifi", "hotspot", "ifname", iface, "con-name", connectionName, ...bandArgs(false)]], callback);
    }

    function startWith(ssid: string, password: string, use5GHz: bool, callback: var): void {
        const iface = adapter?.device ?? "";
        if (profileExists)
            run([["connection", "modify", connectionName, "connection.interface-name", iface, "wifi.ssid", ssid, "wifi-sec.psk", password, "wifi.band", use5GHz ? "a" : "bg", "wifi.channel", use5GHz ? "" : "6"], ["connection", "up", connectionName]], callback);
        else
            run([["device", "wifi", "hotspot", "ifname", iface, "con-name", connectionName, "ssid", ssid, "password", password, ...bandArgs(use5GHz)]], callback);
    }

    function bandArgs(use5GHz: bool): list<string> {
        // NetworkManager can pick channel 12/13 on 2.4 GHz, which many adapters can't host on
        return use5GHz ? ["band", "a"] : ["band", "bg", "channel", "6"];
    }

    // Runs nmcli commands in order, stopping at the first failure
    function run(commands: var, callback: var): void {
        busy = true;
        Nmcli.executeCommand(commands[0], result => {
            if (result.success && commands.length > 1) {
                run(commands.slice(1), callback);
                return;
            }

            loadProfile();
            Nmcli.getWirelessInterfaces(() => {
                busy = false;
                activeChanged(); // Force bindings to reeval (mainly for switches)
                callback(result);
            });
        });
    }

    function errorMessage(result: var): string {
        return result.error.trim().split("\n").pop().replace(/^Error: /, "");
    }

    function loadProfile(): void {
        Nmcli.executeCommand(["-s", "-e", "no", "-g", "802-11-wireless.ssid,802-11-wireless-security.psk,802-11-wireless.band", "connection", "show", connectionName], result => {
            const [name, psk, band] = result.success ? result.output.split("\n") : [];
            profileExists = result.success;
            ssid = name ?? "";
            password = psk ?? "";
            use5GHz = band === "a";
        });
    }

    function refresh(): void {
        if (!active)
            return;

        clientsProc.running = true;
        // "connected (local only)" means there's no other connection to share
        Nmcli.executeCommand(["-g", "STATE", "general"], result => noInternet = active && result.output.includes("local only"));
    }

    onActiveChanged: {
        if (!active) {
            clients = [];
            noInternet = false;
        }
    }

    Component.onCompleted: {
        loadProfile();
        Nmcli.getWirelessInterfaces(() => {});
    }

    Process {
        id: clientsProc

        // The DHCP leases are only readable by root, so get device names from dnsmasq's log
        command: ["sh", "-c", 'iw dev "$1" station dump; ip -4 neigh show dev "$1"; journalctl -t dnsmasq-dhcp --since -1h -o cat -g "DHCPACK\\($1\\)"', "sh", root.adapter?.device ?? ""]
        stdout: StdioCollector {
            onStreamFinished: {
                const ips = {};
                const names = {};
                const macs = [];
                for (const line of text.split("\n")) {
                    const station = line.match(/^Station (\S+)/);
                    const neighbour = line.match(/^(\S+) .*lladdr (\S+)/);
                    const lease = line.match(/^DHCPACK\S+ \S+ (\S+) (\S+)/);
                    if (station)
                        macs.push(station[1]);
                    else if (neighbour)
                        ips[neighbour[2]] = neighbour[1];
                    else if (lease)
                        names[lease[1]] = lease[2];
                }
                const clients = macs.map(mac => ({
                            mac,
                            ip: ips[mac] ?? "",
                            name: names[mac] ?? ""
                        }));

                // Only update on change so the list doesn't get rebuilt every refresh
                if (root.active && JSON.stringify(clients) !== JSON.stringify(root.clients))
                    root.clients = clients;
            }
        }
    }
}
