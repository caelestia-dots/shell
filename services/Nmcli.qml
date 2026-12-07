pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import Caelestia.I18n

Singleton {
    id: root

    property var deviceStatus: null
    property var wirelessInterfaces: []
    property var ethernetInterfaces: []
    property bool isConnected: false
    readonly property bool connecting: wirelessInterfaces.some(i => isConnectingState(i.state))
    property string activeInterface: ""
    property string activeConnection: ""
    property bool wifiEnabled: true
    readonly property bool scanning: rescanProc.running
    readonly property list<AccessPoint> networks: []
    readonly property AccessPoint active: networks.find(n => n.active) ?? null
    property list<string> savedConnections: []
    property list<string> savedConnectionSsids: []
    // Map of saved Wi-Fi SSID (lowercased) -> security type
    property var savedConnectionSecurity: ({})
    // Saved Wi-Fi profiles: {name, uuid, ssid, keyMgmt, bssid, seenBssids}. A profile's name doesn't have to match its SSID
    // (nmcli names duplicates "<ssid> 1", installers use "Auto <ssid>"), so saved networks are addressed by uuid
    property var savedProfiles: []
    // NetworkManager's own (cached) internet check: full / limited / portal / none / unknown
    property string connectivity: "unknown"
    property bool savedLoadBusy: false
    property bool savedLoadAgain: false
    property var savedLoadWaiters: []
    // Profile created by the connection attempt in progress, so a failed attempt only removes what it created
    property var newProfile: null

    property var wifiConnectionQueue: []
    property int currentSsidQueryIndex: 0
    property var pendingConnection: null
    property var wirelessDeviceDetails: null
    property var ethernetDeviceDetails: null
    property string ethernetDataUsage: ""
    // Link speed of the active ethernet interface (from sysfs), e.g. "1 Gbps".
    property string ethernetSpeed: ""
    readonly property list<EthernetDevice> ethernetDevices: []
    readonly property EthernetDevice activeEthernet: ethernetDevices.find(d => d.connected) ?? null
    // True when at least one wired device has a carrier (cable plugged in).
    // nmcli reports "unavailable" for ethernet NICs with no link, so we treat
    // anything other than that as a usable connection.
    readonly property bool hasAvailableEthernet: ethernetDevices.some(d => d.state !== "unavailable")
    property list<var> activeProcesses: []

    readonly property alias connectionCheckTimer: connectionCheckTimer
    readonly property alias immediateCheckTimer: immediateCheckTimer

    // Constants
    readonly property string deviceTypeWifi: "wifi"
    readonly property string deviceTypeEthernet: "ethernet"
    readonly property string connectionTypeWireless: "802-11-wireless"
    readonly property string nmcliCommandDevice: "device"
    readonly property string nmcliCommandConnection: "connection"
    readonly property string nmcliCommandWifi: "wifi"
    readonly property string nmcliCommandRadio: "radio"
    readonly property string deviceStatusFields: "DEVICE,TYPE,STATE,CONNECTION"
    readonly property string connectionListFields: "NAME,UUID,TYPE"
    readonly property string wirelessSsidField: "802-11-wireless.ssid"
    readonly property string wirelessSeenBssidsField: "802-11-wireless.seen-bssids"
    readonly property string networkListFields: "SSID,SIGNAL,SECURITY"
    readonly property string networkDetailFields: "ACTIVE,SIGNAL,FREQ,SSID,BSSID,SECURITY"
    readonly property string securityKeyMgmt: "802-11-wireless-security.key-mgmt"
    readonly property string securityPsk: "802-11-wireless-security.psk"
    readonly property string keyMgmtWpaPsk: "wpa-psk"
    readonly property string connectionParamType: "type"
    readonly property string connectionParamConName: "con-name"
    readonly property string connectionParamIfname: "ifname"
    readonly property string connectionParamSsid: "ssid"
    readonly property string connectionParamBssid: "802-11-wireless.bssid"
    readonly property string connectionParamHidden: "802-11-wireless.hidden"

    signal connectionFailed(string ssid)

    function detectPasswordRequired(error: string): bool {
        if (!error || error.length === 0) {
            return false;
        }

        return (error.includes("Secrets were required") || error.includes("Secrets were required, but not provided") || error.includes("No secrets provided") || error.includes("802-11-wireless-security.psk") || error.includes("password for") || (error.includes("password") && !error.includes("Connection activated") && !error.includes("successfully")) || (error.includes("Secrets") && !error.includes("Connection activated") && !error.includes("successfully")) || (error.includes("802.11") && !error.includes("Connection activated") && !error.includes("successfully"))) && !error.includes("Connection activated") && !error.includes("successfully");
    }

    function parseNetworkOutput(output: string): list<var> {
        if (!output || output.length === 0) {
            return [];
        }

        const allNetworks = output.trim().split("\n").filter(line => line && line.length > 0).map(n => {
            const net = root.splitTerse(n);
            return {
                active: net[0] === "yes",
                strength: parseInt(net[1] || "0", 10) || 0,
                frequency: parseInt(net[2] || "0", 10) || 0,
                // SSIDs are case-sensitive byte strings and may contain spaces at either end; never normalise them
                ssid: net[3] ?? "",
                bssid: (net[4] ?? "").trim(),
                security: (net[5] ?? "").trim()
            };
        }).filter(n => n.ssid && n.ssid.length > 0);

        return allNetworks;
    }

    function deduplicateNetworks(networks: list<var>): list<var> {
        if (!networks || networks.length === 0) {
            return [];
        }

        const rank = network => {
            if (network.active)
                return 2;
            const profile = root.profileFor(network);
            return profile && root.isKnownAccessPoint(profile, network) ? 1 : 0;
        };

        const networkMap = new Map();
        for (const network of networks) {
            const key = `${root.securityFamily(network.security)}:${network.ssid}`;
            const existing = networkMap.get(key);
            if (!existing || rank(network) > rank(existing) || (rank(network) === rank(existing) && network.strength > existing.strength)) {
                networkMap.set(key, network);
            }
        }

        return Array.from(networkMap.values());
    }

    function isConnectionCommand(command: list<string>): bool {
        if (!command || command.length === 0) {
            return false;
        }

        return command.includes(root.nmcliCommandWifi) || command.includes(root.nmcliCommandConnection);
    }

    function parseDeviceStatusOutput(output: string, filterType: string): list<var> {
        if (!output || output.length === 0) {
            return [];
        }

        const interfaces = [];
        const lines = output.trim().split("\n");

        for (const line of lines) {
            const parts = line.split(":");
            if (parts.length >= 2) {
                const deviceType = parts[1];
                let shouldInclude = false;

                if (filterType === root.deviceTypeWifi && deviceType === root.deviceTypeWifi) {
                    shouldInclude = true;
                } else if (filterType === root.deviceTypeEthernet && deviceType === root.deviceTypeEthernet) {
                    shouldInclude = true;
                } else if (filterType === "both" && (deviceType === root.deviceTypeWifi || deviceType === root.deviceTypeEthernet)) {
                    shouldInclude = true;
                }

                if (shouldInclude) {
                    interfaces.push({
                        device: parts[0] || "",
                        type: parts[1] || "",
                        state: parts[2] || "",
                        connection: parts[3] || ""
                    });
                }
            }
        }

        return interfaces;
    }

    function isConnectedState(state: string): bool {
        if (!state || state.length === 0) {
            return false;
        }

        return state === "100 (connected)" || state === "connected" || state.startsWith("connected");
    }

    function isConnectingState(state: string): bool {
        return !!state && state.startsWith("connecting");
    }

    function connectingSsid(): string {
        const iface = root.wirelessInterfaces.find(i => isConnectingState(i.state));
        // the device reports the profile name, the UI compares SSIDs
        return iface ? root.ssidOfConnection(iface.connection) : "";
    }

    // stdin, when given, is written to the process and then closed. Secrets go this way (with
    // `passwd-file /dev/stdin`) because command line arguments are readable by every process of the same user.
    function executeCommand(args: list<string>, callback: var, stdin: string): void {
        const proc = commandProc.createObject(root);
        proc.cmdArgs = ["nmcli", ...args];
        proc.callback = callback;
        proc.stdinEnabled = !!stdin;

        activeProcesses.push(proc);

        proc.processFinished.connect(() => {
            const index = activeProcesses.indexOf(proc);
            if (index >= 0) {
                activeProcesses.splice(index, 1);
            }
        });

        Qt.callLater(() => {
            proc.exec(proc.cmdArgs);
            if (stdin) {
                proc.write(stdin);
                proc.stdinEnabled = false;
            }
        });
    }

    function getDeviceStatus(callback: var): void {
        executeCommand(["-t", "-f", root.deviceStatusFields, root.nmcliCommandDevice, "status"], result => {
            if (callback)
                callback(result.output);
        });
    }

    function getWirelessInterfaces(callback: var): void {
        executeCommand(["-t", "-f", root.deviceStatusFields, root.nmcliCommandDevice, "status"], result => {
            const interfaces = parseDeviceStatusOutput(result.output, root.deviceTypeWifi);
            root.wirelessInterfaces = interfaces;
            if (callback)
                callback(interfaces);
        });
    }

    function getEthernetInterfaces(callback: var): void {
        executeCommand(["-t", "-f", root.deviceStatusFields, root.nmcliCommandDevice, "status"], result => {
            const interfaces = parseDeviceStatusOutput(result.output, root.deviceTypeEthernet);
            const applyInterfaces = filtered => {
                const devices = filtered.map(iface => ({
                            interface: iface.device,
                            type: iface.type,
                            state: iface.state,
                            connection: iface.connection,
                            connected: isConnectedState(iface.state),
                            ipAddress: "",
                            gateway: "",
                            dns: [],
                            subnet: "",
                            macAddress: "",
                            speed: ""
                        }));

                root.ethernetInterfaces = filtered;
                syncEthernetDevices(devices);
                if (callback)
                    callback(filtered);
            };

            if (interfaces.length === 0) {
                applyInterfaces([]);
                return;
            }

            // NetworkManager reports container/VM veth pairs (Docker, Podman,
            // etc.) as type "ethernet" too, so they'd show up here like real
            // connections. A physical NIC always has
            // /sys/class/net/<iface>/device; veth/bridge/tun interfaces
            // never do, so that's how we tell them apart.
            const proc = physicalCheckProc.createObject(root);
            proc.callback = result => {
                if (!result.success) {
                    console.warn(lc, `Failed to classify ethernet interfaces (exited: ${result.exitCode}); keeping the unfiltered list.`);
                    applyInterfaces(interfaces);
                    return;
                }

                const physicalSet = result.output.trim().split("\n").filter(l => l.length > 0);
                const filtered = interfaces.filter(iface => physicalSet.includes(iface.device));

                applyInterfaces(filtered);
            };

            proc.exec(["sh", "-c", 'test -d /sys/class/net || exit 1; for i do [ -e "/sys/class/net/$i/device" ] && printf "%s\\n" "$i"; done; exit 0', "sh", ...interfaces.map(iface => iface.device)]);
        });
    }

    // Sync a list of ethernet devices to the existing device list. Same logic as getNetworks
    function syncEthernetDevices(devices: list<var>): void {
        const rDevices = root.ethernetDevices;

        const newMap = new Map();
        for (const d of devices)
            newMap.set(d.interface, d);

        for (let i = rDevices.length - 1; i >= 0; i--) {
            if (!newMap.has(rDevices[i].iface)) {
                const removed = rDevices.splice(i, 1)[0];
                removed.destroy();
            }
        }

        const existingMap = new Map();
        for (const rd of rDevices)
            existingMap.set(rd.iface, rd);

        for (const [iface, data] of newMap) {
            const match = existingMap.get(iface);
            if (match)
                match.lastIpcObject = data;
            else
                rDevices.push(ethComp.createObject(root, {
                    lastIpcObject: data
                }));
        }
    }

    function connectEthernet(connectionName: string, interfaceName: string, callback: var): void {
        if (connectionName && connectionName.length > 0) {
            executeCommand([root.nmcliCommandConnection, "up", connectionName], result => {
                if (result.success) {
                    Qt.callLater(() => {
                        getEthernetInterfaces(() => {});
                        if (interfaceName && interfaceName.length > 0) {
                            Qt.callLater(() => {
                                getEthernetDeviceDetails(interfaceName, () => {});
                            }, 1000);
                        }
                    }, 500);
                }
                if (callback)
                    callback(result);
            });
        } else if (interfaceName && interfaceName.length > 0) {
            executeCommand([root.nmcliCommandDevice, "connect", interfaceName], result => {
                if (result.success) {
                    Qt.callLater(() => {
                        getEthernetInterfaces(() => {});
                        Qt.callLater(() => {
                            getEthernetDeviceDetails(interfaceName, () => {});
                        }, 1000);
                    }, 500);
                }
                if (callback)
                    callback(result);
            });
        } else {
            if (callback)
                callback({
                    success: false,
                    output: "",
                    error: "No connection name or interface specified",
                    exitCode: -1
                });
        }
    }

    function disconnectEthernet(connectionName: string, callback: var): void {
        if (!connectionName || connectionName.length === 0) {
            if (callback)
                callback({
                    success: false,
                    output: "",
                    error: "No connection name specified",
                    exitCode: -1
                });
            return;
        }

        executeCommand([root.nmcliCommandConnection, "down", connectionName], result => {
            if (result.success) {
                root.ethernetDeviceDetails = null;
                Qt.callLater(() => {
                    getEthernetInterfaces(() => {});
                }, 500);
            }
            if (callback)
                callback(result);
        });
    }

    function getAllInterfaces(callback: var): void {
        executeCommand(["-t", "-f", root.deviceStatusFields, root.nmcliCommandDevice, "status"], result => {
            const interfaces = parseDeviceStatusOutput(result.output, "both");
            if (callback)
                callback(interfaces);
        });
    }

    function isInterfaceConnected(interfaceName: string, callback: var): void {
        executeCommand([root.nmcliCommandDevice, "status"], result => {
            const lines = result.output.trim().split("\n");
            for (const line of lines) {
                const parts = line.split(/\s+/);
                if (parts.length >= 3 && parts[0] === interfaceName) {
                    const connected = isConnectedState(parts[2]);
                    if (callback)
                        callback(connected);
                    return;
                }
            }
            if (callback)
                callback(false);
        });
    }

    function connectToNetworkWithPasswordCheck(ssid: string, isSecure: bool, callback: var, bssid: string): void {
        if (isSecure) {
            const hasBssid = bssid !== undefined && bssid !== null && bssid.length > 0;
            connectWireless(ssid, "", bssid, result => {
                if (result.success) {
                    if (callback)
                        callback({
                            success: true,
                            usedSavedPassword: true,
                            output: result.output,
                            error: "",
                            exitCode: 0
                        });
                } else if (result.needsPassword) {
                    if (callback)
                        callback({
                            success: false,
                            needsPassword: true,
                            output: result.output,
                            error: result.error,
                            exitCode: result.exitCode
                        });
                } else {
                    if (callback)
                        callback(result);
                }
            });
        } else {
            connectWireless(ssid, "", bssid, callback);
        }
    }

    function connectToNetwork(ssid: string, password: string, bssid: string, callback: var): void {
        connectWireless(ssid, password, bssid, callback);
    }

    function connectWireless(ssid: string, password: string, bssid: string, callback: var, retryCount: int): void {
        const hasBssid = bssid !== undefined && bssid !== null && bssid.length > 0;
        const retries = retryCount !== undefined ? retryCount : 0;
        const maxRetries = 2;

        if (ssid.startsWith("-") && !hasBssid) {
            if (callback)
                callback({
                    success: false,
                    output: "",
                    error: "Unsupported network name",
                    exitCode: -1,
                    needsPassword: false
                });
            return;
        }

        if (callback) {
            root.pendingConnection = {
                ssid: ssid,
                bssid: hasBssid ? bssid : "",
                callback: callback,
                retryCount: retries
            };
            connectionCheckTimer.start();
            immediateCheckTimer.checkCount = 0;
            immediateCheckTimer.start();
        }

        if (password && password.length > 0) {
            createConnectionWithPassword(ssid, hasBssid ? bssid.toUpperCase() : "", password, callback);
            return;
        }

        let cmd = [root.nmcliCommandDevice, root.nmcliCommandWifi, "connect", root.connectTarget(ssid, bssid)];
        if (hasBssid) {
            cmd.push("bssid", bssid);
        }
        executeCommand(cmd, result => {
            if (result.needsPassword && callback) {
                if (callback)
                    callback(result);
                return;
            }

            if (!result.success && root.pendingConnection && retries < maxRetries) {
                console.warn(lc, "Connection failed, retrying... (attempt " + (retries + 1) + "/" + maxRetries + ")");
                Qt.callLater(() => {
                    connectWireless(ssid, password, bssid, callback, retries + 1);
                }, 1000);
            } else if (!result.success && root.pendingConnection) {} else if (result.success && callback) {} else if (!result.success && !root.pendingConnection) {
                if (callback)
                    callback(result);
            }
        });
    }

    function createConnectionWithPassword(ssid: string, bssidUpper: string, password: string, callback: var): void {
        checkAndDeleteConnection(ssid, "psk", () => {
            // The profile is created without the secret; it is supplied on stdin when the profile is activated
            const cmd = [root.nmcliCommandConnection, "add", root.connectionParamType, root.deviceTypeWifi, root.connectionParamConName, ssid, root.connectionParamIfname, "*", root.connectionParamSsid, ssid, root.securityKeyMgmt, root.keyMgmtWpaPsk];

            executeCommand(cmd, result => {
                if (result.success) {
                    activateNewProfile(result, ssid, callback, password, bssidUpper);
                } else {
                    const hasDuplicateWarning = result.error && (result.error.includes("another connection with the name") || result.error.includes("Reference the connection by its uuid"));

                    if (hasDuplicateWarning || (result.exitCode > 0 && result.exitCode < 10)) {
                        loadSavedConnections(() => {});
                        activateConnection(ssid, callback, password, bssidUpper);
                    } else if (callback) {
                        callback(result);
                    }
                }
            });
        });
    }

    function checkAndDeleteConnection(ssid: string, family: string, callback: var): void {
        // Only saved Wi-Fi profiles with exactly this SSID and security family are removed, by uuid. Deleting by
        // name would also remove any VPN or Ethernet connection that happens to be called like the SSID.
        loadSavedConnections(() => {
            const uuids = root.profilesFor(ssid, family).map(profile => profile.uuid);
            let i = 0;
            const next = () => {
                if (i >= uuids.length) {
                    root.savedProfiles = root.savedProfiles.filter(profile => !uuids.includes(profile.uuid));
                    Qt.callLater(() => {
                        if (callback)
                            callback();
                    }, 300);
                    return;
                }
                executeCommand([root.nmcliCommandConnection, "delete", "uuid", uuids[i++]], () => next());
            };
            next();
        });
    }

    // bssid, when given, only steers this activation to that access point; it is not saved in the profile, so the
    // connection can still roam between the bands and mesh nodes of the same network.
    function activateConnection(connectionName: string, callback: var, password: string, bssid: string): void {
        const withSecret = !!password;
        if (withSecret && /[\r\n]/.test(password)) {
            if (callback)
                callback({
                    success: false,
                    output: "",
                    error: "Invalid password",
                    exitCode: -1,
                    needsPassword: false
                });
            return;
        }

        const cmd = [root.nmcliCommandConnection, "up", connectionName];
        const device = root.wirelessInterfaces.length > 0 ? root.wirelessInterfaces[0].device : "";
        if (bssid && device)
            cmd.push(root.connectionParamIfname, device, "ap", bssid);
        if (withSecret)
            cmd.push("passwd-file", "/dev/stdin");
        executeCommand(cmd, result => {
            if (callback)
                callback(result);
        }, withSecret ? `${root.securityPsk}:${password}\n` : "");
    }

    function loadSavedConnections(callback: var): void {
        // parseConnectionList and queryNextSsid share state, so loads must not overlap: a load requested
        // while one is running triggers exactly one fresh run afterwards
        if (callback)
            root.savedLoadWaiters.push(callback);
        if (root.savedLoadBusy) {
            root.savedLoadAgain = true;
            return;
        }
        root.savedLoadBusy = true;
        root.savedLoadAgain = false;

        const finish = list => {
            root.savedLoadBusy = false;
            if (root.savedLoadAgain) {
                root.savedLoadAgain = false;
                root.loadSavedConnections(null);
                return;
            }
            const waiters = root.savedLoadWaiters;
            root.savedLoadWaiters = [];
            for (const waiter of waiters)
                waiter(list);
        };

        executeCommand(["-t", "-f", root.connectionListFields, root.nmcliCommandConnection, "show"], result => {
            if (!result.success) {
                root.savedConnections = [];
                root.savedConnectionSsids = [];
                root.savedConnectionSecurity = {};
                root.savedProfiles = [];
                finish([]);
                return;
            }

            parseConnectionList(result.output, finish);
        });
    }

    function parseConnectionList(output: string, callback: var): void {
        const lines = output.trim().split("\n").filter(line => line.length > 0);
        const wifiConnections = [];
        const connections = [];

        for (const line of lines) {
            const parts = root.splitTerse(line);
            if (parts.length >= 3) {
                const name = parts[0];
                const uuid = parts[1];
                const type = parts[2];
                connections.push(name);

                if (type === root.connectionTypeWireless) {
                    wifiConnections.push({
                        name: name,
                        uuid: uuid
                    });
                }
            }
        }

        root.savedConnections = connections;

        root.savedConnectionSecurity = {};
        root.savedProfiles = [];

        if (wifiConnections.length > 0) {
            root.wifiConnectionQueue = wifiConnections;
            root.currentSsidQueryIndex = 0;
            root.savedConnectionSsids = [];
            queryNextSsid(callback);
        } else {
            root.savedConnectionSsids = [];
            root.wifiConnectionQueue = [];
            if (callback)
                callback(root.savedConnectionSsids);
        }
    }

    function queryNextSsid(callback: var): void {
        if (root.currentSsidQueryIndex < root.wifiConnectionQueue.length) {
            const entry = root.wifiConnectionQueue[root.currentSsidQueryIndex];
            root.currentSsidQueryIndex++;

            executeCommand(["-t", "-f", `${root.wirelessSsidField},${root.securityKeyMgmt},${root.connectionParamBssid},${root.wirelessSeenBssidsField}`, root.nmcliCommandConnection, "show", "uuid", entry.uuid], result => {
                if (result.success) {
                    processSsidOutput(result.output, entry);
                }
                queryNextSsid(callback);
            });
        } else {
            root.wifiConnectionQueue = [];
            root.currentSsidQueryIndex = 0;
            if (callback)
                callback(root.savedConnectionSsids);
        }
    }

    function processSsidOutput(output: string, entry: var): void {
        const ssidPrefix = "802-11-wireless.ssid:";
        const keyMgmtPrefix = `${root.securityKeyMgmt}:`;
        const bssidPrefix = `${root.connectionParamBssid}:`;
        const seenPrefix = `${root.wirelessSeenBssidsField}:`;

        let ssid = "";
        let keyMgmt = "";
        let bssid = "";
        let seen = "";
        // no trim() here: an SSID may legitimately end in a space and would lose it when it is the last line
        for (const line of output.split("\n")) {
            if (line.startsWith(ssidPrefix))
                ssid = line.substring(ssidPrefix.length);
            else if (line.startsWith(keyMgmtPrefix))
                keyMgmt = line.substring(keyMgmtPrefix.length).trim();
            else if (line.startsWith(bssidPrefix))
                bssid = line.substring(bssidPrefix.length).trim();
            else if (line.startsWith(seenPrefix))
                seen = line.substring(seenPrefix.length).trim();
        }

        if (!ssid || ssid.length === 0)
            return;

        const profiles = root.savedProfiles.slice();
        profiles.push({
            name: entry.name,
            uuid: entry.uuid,
            ssid: ssid,
            keyMgmt: keyMgmt,
            bssid: bssid.toLowerCase(),
            seenBssids: seen.length > 0 ? seen.toLowerCase().split(",").map(b => b.trim()) : []
        });
        root.savedProfiles = profiles;

        if (!root.savedConnectionSsids.some(saved => saved === ssid)) {
            const newList = root.savedConnectionSsids.slice();
            newList.push(ssid);
            root.savedConnectionSsids = newList;
        }

        const security = Object.assign({}, root.savedConnectionSecurity);
        security[ssid.toLowerCase()] = keyMgmt;
        root.savedConnectionSecurity = security;
    }

    function securityLabel(keyMgmt: string): string {
        switch ((keyMgmt || "").trim().toLowerCase()) {
        case "":
        case "none":
            return Tr.trCtx("Open", "wifi security type");
        case "sae":
            return "WPA3";
        case "wpa-psk":
            return "WPA2";
        case "wpa-eap":
        case "wpa-eap-suite-b-192":
            return Tr.tr("Enterprise");
        case "owe":
            return Tr.tr("Enhanced Open");
        case "ieee8021x":
            return "802.1X";
        default:
            return keyMgmt.trim();
        }
    }

    // Cached security label for a saved SSID, or "" if unknown (e.g. not loaded).
    function savedSecurityFor(ssid: string): string {
        if (!ssid || ssid.length === 0)
            return "";
        return root.savedConnectionSecurity[ssid.toLowerCase().trim()] || "";
    }

    function hasSavedProfile(ssid: string): bool {
        return !!ssid && root.savedProfiles.some(profile => profile.ssid === ssid);
    }

    // Adds and connects to an SSID by name. When hidden is true the profile is
    // created with 802-11-wireless.hidden=yes so NetworkManager actively probes
    // for it.
    function addHiddenNetwork(ssid: string, password: string, security: string, hidden: bool, callback: var): void {
        if (!ssid || ssid.length === 0) {
            if (callback)
                callback({
                    success: false,
                    output: "",
                    error: "No SSID specified",
                    exitCode: -1
                });
            return;
        }

        const isSecure = security && security !== "none";

        // Remove any stale profile with the same name first so we don't collide.
        checkAndDeleteConnection(ssid, isSecure ? "psk" : "open", () => {
            let cmd = [root.nmcliCommandConnection, "add", root.connectionParamType, root.deviceTypeWifi, root.connectionParamConName, ssid, root.connectionParamIfname, "*", root.connectionParamSsid, ssid, root.connectionParamHidden, hidden ? "yes" : "no"];

            if (isSecure) {
                cmd.push(root.securityKeyMgmt, root.keyMgmtWpaPsk);
            }

            executeCommand(cmd, result => {
                if (result.success) {
                    activateNewProfile(result, ssid, callback, isSecure ? password : "");
                } else {
                    const hasDuplicateWarning = result.error && (result.error.includes("another connection with the name") || result.error.includes("Reference the connection by its uuid"));

                    if (hasDuplicateWarning) {
                        loadSavedConnections(() => {});
                        activateConnection(ssid, callback, isSecure ? password : "");
                    } else if (callback) {
                        callback(result);
                    }
                }
            });
        });
    }

    // Reads whether a saved connection auto-connects.
    function getAutoconnect(connectionName: string, callback: var): void {
        connectionName = root.profileId(connectionName);
        if (!connectionName || connectionName.length === 0) {
            if (callback)
                callback(true);
            return;
        }
        executeCommand(["-t", "-f", "connection.autoconnect", root.nmcliCommandConnection, "show", connectionName], result => {
            let auto = true;
            if (result.success) {
                const line = result.output.trim();
                const idx = line.indexOf(":");
                if (idx >= 0)
                    auto = line.slice(idx + 1).trim() !== "no";
            }
            if (callback)
                callback(auto);
        });
    }

    // Toggles auto-connect for a saved connection. When turned OFF, also makes
    // NetworkManager ask for the password on the next manual connect instead of
    // silently reusing the stored one (psk-flags 2 = "not saved, always ask");
    // turning it back ON restores psk-flags 0 so the next password is saved.
    function setAutoconnect(connectionName: string, enabled: bool, callback: var): void {
        connectionName = root.profileId(connectionName);
        if (!connectionName || connectionName.length === 0) {
            if (callback)
                callback({
                    success: false,
                    output: "",
                    error: "No connection specified",
                    exitCode: -1
                });
            return;
        }

        let cmd = [root.nmcliCommandConnection, "modify", connectionName, "connection.autoconnect", enabled ? "yes" : "no"];

        if (enabled) {
            cmd.push("802-11-wireless-security.psk-flags", "0");
        } else {
            cmd.push("802-11-wireless-security.psk-flags", "2");
            cmd.push("802-11-wireless-security.psk", "");
        }

        executeCommand(cmd, result => {
            // For open networks the security fields don't exist; nmcli then
            // errors. Retry with just the autoconnect change so it still works.
            if (!result.success && result.error && (result.error.includes("802-11-wireless-security") || result.error.includes("is not a valid property") || result.error.includes("Error: invalid"))) {
                executeCommand([root.nmcliCommandConnection, "modify", connectionName, "connection.autoconnect", enabled ? "yes" : "no"], retryResult => {
                    if (callback)
                        callback(retryResult);
                });
                return;
            }
            if (callback)
                callback(result);
        });
    }

    function forgetNetwork(ssid: string, callback: var): void {
        if (!ssid || ssid.length === 0) {
            if (callback)
                callback({
                    success: false,
                    output: "",
                    error: "No SSID specified",
                    exitCode: -1
                });
            return;
        }

        const finish = result => {
            // Drop it from the saved list right away, then re-read the truth from NetworkManager
            root.savedProfiles = root.savedProfiles.filter(profile => profile.ssid !== ssid);
            root.savedConnectionSsids = root.savedConnectionSsids.filter(saved => saved !== ssid);
            const security = Object.assign({}, root.savedConnectionSecurity);
            delete security[ssid.toLowerCase()];
            root.savedConnectionSecurity = security;

            loadSavedConnections(() => getNetworks(() => {}));
            if (callback)
                callback(result);
        };

        // Fresh read first (profiles can change outside the shell); only Wi-Fi profiles are ever deleted
        loadSavedConnections(() => {
            const uuids = root.profilesFor(ssid).map(profile => profile.uuid);
            if (uuids.length === 0) {
                finish({
                    success: false,
                    output: "",
                    error: "No saved profile for " + ssid,
                    exitCode: -1
                });
                return;
            }

            let deleted = 0;
            let last = null;
            let i = 0;
            const next = () => {
                if (i >= uuids.length) {
                    finish(deleted > 0 ? {
                        success: true,
                        output: "",
                        error: "",
                        exitCode: 0
                    } : last);
                    return;
                }
                executeCommand([root.nmcliCommandConnection, "delete", "uuid", uuids[i++]], result => {
                    last = result;
                    if (result.success)
                        deleted++;
                    next();
                });
            };
            next();
        });
    }

    // Splits one line of nmcli terse output on unescaped ':' and unescapes "\:" and "\\"
    function splitTerse(line: string): list<string> {
        const out = [];
        let current = "";
        for (let i = 0; i < line.length; i++) {
            const c = line[i];
            if (c === "\\" && i + 1 < line.length) {
                current += line[i + 1];
                i++;
            } else if (c === ":") {
                out.push(current);
                current = "";
            } else {
                current += c;
            }
        }
        out.push(current);
        return out;
    }

    // Saved Wi-Fi profiles for exactly this SSID, optionally only those of one security family
    function profilesFor(ssid: string, family: var): var {
        return ssid ? root.savedProfiles.filter(profile => profile.ssid === ssid && (!family || root.keyMgmtFamily(profile.keyMgmt) === family)) : [];
    }

    // nmcli identifier for a saved network by SSID: the profile uuid when there is one, else the value unchanged
    function profileId(ref: string): string {
        const found = root.profilesFor(ref);
        return found.length > 0 ? found[0].uuid : ref;
    }

    // SSID of the saved Wi-Fi profile called `name`
    function ssidOfConnection(name: string): string {
        const profile = root.savedProfiles.find(p => p.name === name);
        return profile ? profile.ssid : name;
    }

    // Broad security family of a scan result ("WPA2", "WPA3", "WPA2 802.1X", "--", ...)
    function securityFamily(security: string): string {
        const s = (security || "").trim().toLowerCase();
        if (s === "" || s === "--" || s === "none")
            return "open";
        if (s === "owe")
            return "owe";
        if (s.includes("802.1x") || s.includes("eap"))
            return "eap";
        if (s.includes("wep"))
            return "wep";
        return "psk";
    }

    // Same families, from a profile's 802-11-wireless-security.key-mgmt
    function keyMgmtFamily(keyMgmt: string): string {
        switch ((keyMgmt || "").trim().toLowerCase()) {
        case "":
        case "none":
            return "open";
        case "owe":
            return "owe";
        case "wpa-eap":
        case "wpa-eap-suite-b-192":
        case "ieee8021x":
            return "eap";
        default:
            return "psk";
        }
    }

    // The saved profile this access point belongs to. The SSID alone proves nothing (anyone can broadcast
    // any name), so the security family must match too, and so must the BSSID if the profile is pinned to one.
    function profileFor(ap: var): var {
        if (!ap || !ap.ssid)
            return null;
        const family = root.securityFamily(ap.security);
        const bssid = (ap.bssid || "").toLowerCase();
        return root.profilesFor(ap.ssid).find(profile => root.keyMgmtFamily(profile.keyMgmt) === family && (!profile.bssid || profile.bssid === bssid)) ?? null;
    }

    // SSID for display only. Control and bidirectional-override characters are replaced so a hostile name cannot
    // reorder or hide the text around it; the real SSID is still what is compared and passed to nmcli.
    function displaySsid(ssid: string): string {
        return (ssid || "").replace(/[\u0000-\u001f\u007f-\u009f\u200b-\u200f\u2028-\u202e\u2066-\u2069\ufeff]/g, "\ufffd");
    }

    // Short, readable reason for a failed nmcli connection command
    function friendlyError(error: string): string {
        const e = (error || "").trim();
        if (e.length === 0)
            return Tr.tr("Couldn't connect");
        if (/secrets/i.test(e))
            return Tr.tr("Wrong or missing password");
        if (/not authori[sz]ed|polkit|permission/i.test(e))
            return Tr.tr("Not allowed to change network settings");
        if (/could not be found|No network with SSID|not found|not compatible/i.test(e))
            return Tr.tr("Network not found - move closer and rescan");
        if (/timeout|timed out/i.test(e))
            return Tr.tr("Timed out - check the signal and try again");
        if (/No suitable device|unavailable|not available|rfkill|disabled/i.test(e))
            return Tr.tr("Wi-Fi adapter isn't available");
        return e.split("\n")[0].replace(/^Error:\s*/, "");
    }

    // Activates the saved profile that matches this access point (by uuid, pinned to its bssid). The callback
    // receives {success, error, needsPassword, noProfile}: needsPassword means the stored profile has no usable
    // secret, noProfile means nothing saved matches this AP (e.g. a same-named network with other security).
    function connectSavedProfile(ap: var, callback: var): void {
        const run = () => {
            const profile = root.profileFor(ap);
            if (!profile) {
                if (callback)
                    callback({
                        success: false,
                        noProfile: true,
                        needsPassword: false,
                        output: "",
                        error: "",
                        exitCode: -1
                    });
                return;
            }

            const cmd = ["-w", "30", root.nmcliCommandConnection, "up", "uuid", profile.uuid];
            const device = root.wirelessInterfaces.length > 0 ? root.wirelessInterfaces[0].device : "";
            if (device && ap.bssid)
                cmd.push(root.connectionParamIfname, device, "ap", ap.bssid);
            executeCommand(cmd, result => {
                if (callback)
                    callback(result);
            });
        };

        if (root.profileFor(ap))
            run();
        else
            loadSavedConnections(() => run());
    }

    function refreshConnectivity(): void {
        executeCommand(["-t", "-g", "CONNECTIVITY", "general"], result => {
            if (result.success)
                root.connectivity = result.output.trim() || "unknown";
        });
    }

    // "connecting (getting IP configuration)" etc. -> a short label
    function deviceStateDetail(state: string): string {
        const s = (state || "").toLowerCase();
        if (s.includes("need authentication"))
            return Tr.tr("Authenticating...");
        if (s.includes("getting ip"))
            return Tr.tr("Obtaining IP address...");
        if (s.includes("checking ip"))
            return Tr.tr("Checking connection...");
        return Tr.tr("Connecting...");
    }

    function connectedLabel(state: string): string {
        if (/site only|local only/.test(state || ""))
            return Tr.tr("Connected, no internet");
        switch (root.connectivity) {
        case "limited":
        case "none":
            return Tr.tr("Connected, no internet");
        case "portal":
            return Tr.tr("Sign-in required");
        default:
            return Tr.trCtx("Connected", "network connected");
        }
    }

    // Live status line for a Wi-Fi network: connecting detail, connected / no internet / sign-in, or saved.
    // A saved name that does not match this access point's security or pinned bssid is called out rather than
    // shown as "Saved", so a look-alike network is not mistaken for the real one.
    function statusFor(ap: var, connecting: bool): string {
        if (!ap || !ap.ssid)
            return "";
        const iface = root.wirelessInterfaces.find(i => isConnectingState(i.state) && root.ssidOfConnection(i.connection) === ap.ssid);
        if (iface)
            return root.deviceStateDetail(iface.state);
        if (connecting)
            return Tr.tr("Connecting...");
        if (ap.active) {
            const dev = root.wirelessInterfaces.find(i => isConnectedState(i.state));
            return root.connectedLabel(dev ? dev.state : "");
        }
        const profile = root.profileFor(ap);
        if (profile)
            return root.isKnownAccessPoint(profile, ap) ? Tr.trCtx("Saved", "network saved") : Tr.tr("Saved, new access point");
        if (root.hasSavedProfile(ap.ssid))
            return Tr.tr("Same name as a saved network, different security");
        return "";
    }

    function ethernetStatusFor(dev: var): string {
        if (!dev)
            return "";
        const state = dev.state || "";
        if (isConnectingState(state))
            return root.deviceStateDetail(state);
        if (dev.connected)
            return root.connectedLabel(state);
        if (state === "unavailable")
            return Tr.tr("Cable unplugged");
        if (state === "disconnected")
            return Tr.tr("Not connected");
        return "";
    }

    // True when NetworkManager has connected this profile to this exact access point before
    function isKnownAccessPoint(profile: var, ap: var): bool {
        const bssid = (ap.bssid || "").toLowerCase();
        return bssid.length > 0 && (profile.bssid === bssid || profile.seenBssids.includes(bssid));
    }

    // Value for the SSID-or-BSSID argument of `device wifi connect`. nmcli would read an SSID like "--ask" as
    // an option, so for those the BSSID is used instead.
    function connectTarget(ssid: string, bssid: string): string {
        return bssid && ssid.startsWith("-") ? bssid : ssid;
    }

    // Activates the profile that `connection add` just created, by uuid (a name could also be a VPN's or an
    // Ethernet connection's), and remembers it so a failed attempt can discard exactly that profile
    function activateNewProfile(result: var, ssid: string, callback: var, password: string, bssid: string): void {
        const match = /\(([0-9a-f]{8}-[0-9a-f-]{27})\)/i.exec(result.output);
        root.newProfile = match ? {
            ssid: ssid,
            uuid: match[1]
        } : null;
        loadSavedConnections(() => {});
        activateConnection(match ? match[1] : ssid, callback, password, bssid);
    }

    // Removes the profile created by the last connection attempt, and nothing else. Cleaning up "by SSID" would let an
    // access point that makes connections fail wipe an unrelated saved profile.
    function discardNewProfile(ssid: string, callback: var): void {
        const created = root.newProfile;
        root.newProfile = null;
        if (!created || created.ssid !== ssid || (root.active && root.active.ssid === ssid)) {
            if (callback)
                callback({
                    success: false,
                    output: "",
                    error: "No new profile to discard",
                    exitCode: -1
                });
            return;
        }

        executeCommand([root.nmcliCommandConnection, "delete", "uuid", created.uuid], result => {
            root.savedProfiles = root.savedProfiles.filter(profile => profile.uuid !== created.uuid);
            loadSavedConnections(() => getNetworks(() => {}));
            if (callback)
                callback(result);
        });
    }

    function disconnect(interfaceName: string, callback: var): void {
        if (interfaceName && interfaceName.length > 0) {
            executeCommand([root.nmcliCommandDevice, "disconnect", interfaceName], result => {
                if (callback)
                    callback(result.success ? result.output : "");
            });
        } else {
            executeCommand([root.nmcliCommandDevice, "disconnect", root.deviceTypeWifi], result => {
                if (callback)
                    callback(result.success ? result.output : "");
            });
        }
    }

    function disconnectFromNetwork(callback: var): void {
        const done = ok => {
            if (ok)
                getNetworks(() => {});
            if (callback)
                callback(ok);
        };
        const wifiDevice = root.wirelessInterfaces.length > 0 && root.wirelessInterfaces[0].device ? root.wirelessInterfaces[0].device : root.deviceTypeWifi;

        if (active && active.ssid) {
            executeCommand([root.nmcliCommandConnection, "down", root.profileId(active.ssid)], result => {
                if (result.success) {
                    done(true);
                    return;
                }
                // The profile id didn't resolve: disconnect the Wi-Fi device itself
                executeCommand([root.nmcliCommandDevice, "disconnect", wifiDevice], r => done(r.success));
            });
        } else {
            executeCommand([root.nmcliCommandDevice, "disconnect", wifiDevice], result => done(result.success));
        }
    }

    function getDeviceDetails(interfaceName: string, callback: var): void {
        executeCommand([root.nmcliCommandDevice, "show", interfaceName], result => {
            if (callback)
                callback(result.output);
        });
    }

    function refreshStatus(callback: var): void {
        getDeviceStatus(output => {
            const lines = output.trim().split("\n");
            let connected = false;
            let activeIf = "";
            let activeConn = "";

            for (const line of lines) {
                const parts = line.split(":");
                if (parts.length >= 4) {
                    const state = parts[2] || "";
                    if (isConnectedState(state)) {
                        connected = true;
                        activeIf = parts[0] || "";
                        activeConn = parts[3] || "";
                        break;
                    }
                }
            }

            root.isConnected = connected;
            root.activeInterface = activeIf;
            root.activeConnection = activeConn;

            if (callback)
                callback({
                    connected,
                    interface: activeIf,
                    connection: activeConn
                });
        });
    }

    function bringInterfaceUp(interfaceName: string, callback: var): void {
        if (interfaceName && interfaceName.length > 0) {
            executeCommand([root.nmcliCommandDevice, "connect", interfaceName], result => {
                if (callback) {
                    callback(result);
                }
            });
        } else {
            if (callback)
                callback({
                    success: false,
                    output: "",
                    error: "No interface specified",
                    exitCode: -1
                });
        }
    }

    function bringInterfaceDown(interfaceName: string, callback: var): void {
        if (interfaceName && interfaceName.length > 0) {
            executeCommand([root.nmcliCommandDevice, "disconnect", interfaceName], result => {
                if (callback) {
                    callback(result);
                }
            });
        } else {
            if (callback)
                callback({
                    success: false,
                    output: "",
                    error: "No interface specified",
                    exitCode: -1
                });
        }
    }

    function scanWirelessNetworks(interfaceName: string, callback: var): void {
        let cmd = [root.nmcliCommandDevice, root.nmcliCommandWifi, "rescan"];
        if (interfaceName && interfaceName.length > 0) {
            cmd.push(root.connectionParamIfname, interfaceName);
        }
        executeCommand(cmd, result => {
            if (callback) {
                callback(result);
            }
        });
    }

    function rescanWifi(): void {
        rescanProc.running = true;
    }

    function enableWifi(enabled: bool, callback: var): void {
        const cmd = enabled ? "on" : "off";
        executeCommand([root.nmcliCommandRadio, root.nmcliCommandWifi, cmd], result => {
            if (result.success) {
                getWifiStatus(status => {
                    root.wifiEnabled = status;
                    if (callback)
                        callback(result);
                });
            } else {
                if (callback)
                    callback(result);
            }
        });
    }

    function toggleWifi(callback: var): void {
        const newState = !root.wifiEnabled;
        enableWifi(newState, callback);
    }

    function getWifiStatus(callback: var): void {
        executeCommand([root.nmcliCommandRadio, root.nmcliCommandWifi], result => {
            if (result.success) {
                const enabled = result.output.trim() === "enabled";
                root.wifiEnabled = enabled;
                if (callback)
                    callback(enabled);
            } else {
                if (callback)
                    callback(root.wifiEnabled);
            }
        });
    }

    function findNetwork(ssid: string): var {
        return networks.find(n => n.ssid === ssid) ?? null;
    }

    function getNetworks(callback: var): void {
        executeCommand(["-g", root.networkDetailFields, "d", "w"], result => {
            if (!result.success) {
                if (callback)
                    callback([]);
                return;
            }

            const allNetworks = parseNetworkOutput(result.output);
            const networks = deduplicateNetworks(allNetworks);
            const rNetworks = root.networks;

            const newMap = new Map();
            for (const n of networks)
                newMap.set(`${n.frequency}:${n.ssid}:${n.bssid}`, n);

            for (let i = rNetworks.length - 1; i >= 0; i--) {
                const rn = rNetworks[i];
                const key = `${rn.frequency}:${rn.ssid}:${rn.bssid}`;
                if (!newMap.has(key)) {
                    rNetworks.splice(i, 1);
                    rn.destroy();
                }
            }

            const existingMap = new Map();
            for (const rn of rNetworks)
                existingMap.set(`${rn.frequency}:${rn.ssid}:${rn.bssid}`, rn);

            for (const [key, network] of newMap) {
                const match = existingMap.get(key);
                if (match) {
                    match.lastIpcObject = network;
                } else {
                    rNetworks.push(apComp.createObject(root, {
                        lastIpcObject: network
                    }));
                }
            }

            if (callback)
                callback(root.networks);
            checkPendingConnection();
        });
    }

    function getWirelessSSIDs(interfaceName: string, callback: var): void {
        let cmd = ["-t", "-f", root.networkListFields, root.nmcliCommandDevice, root.nmcliCommandWifi, "list"];
        if (interfaceName && interfaceName.length > 0) {
            cmd.push(root.connectionParamIfname, interfaceName);
        }
        executeCommand(cmd, result => {
            if (!result.success) {
                if (callback)
                    callback([]);
                return;
            }

            const ssids = [];
            const lines = result.output.trim().split("\n");
            const seenSSIDs = new Set();

            for (const line of lines) {
                if (!line || line.length === 0)
                    continue;

                const parts = line.split(":");
                if (parts.length >= 1) {
                    const ssid = parts[0].trim();
                    if (ssid && ssid.length > 0 && !seenSSIDs.has(ssid)) {
                        seenSSIDs.add(ssid);
                        const signalStr = parts.length >= 2 ? parts[1].trim() : "";
                        const signal = signalStr ? parseInt(signalStr, 10) : 0;
                        const security = parts.length >= 3 ? parts[2].trim() : "";
                        ssids.push({
                            ssid: ssid,
                            signal: signalStr,
                            signalValue: isNaN(signal) ? 0 : signal,
                            security: security
                        });
                    }
                }
            }

            ssids.sort((a, b) => {
                return b.signalValue - a.signalValue;
            });

            if (callback)
                callback(ssids);
        });
    }

    function handlePasswordRequired(proc: var, error: string, output: string, exitCode: int): bool {
        if (!proc || !error || error.length === 0) {
            return false;
        }

        if (!isConnectionCommand(proc.cmdArgs) || !root.pendingConnection || !root.pendingConnection.callback) {
            return false;
        }

        const needsPassword = detectPasswordRequired(error);

        if (needsPassword && !proc.callbackCalled && root.pendingConnection) {
            connectionCheckTimer.stop();
            immediateCheckTimer.stop();
            immediateCheckTimer.checkCount = 0;
            const pending = root.pendingConnection;
            root.pendingConnection = null;
            proc.callbackCalled = true;
            const result = {
                success: false,
                output: output || "",
                error: error,
                exitCode: exitCode,
                needsPassword: true
            };
            if (pending.callback) {
                pending.callback(result);
            }
            if (proc.callback && proc.callback !== pending.callback) {
                proc.callback(result);
            }
            return true;
        }

        return false;
    }

    function checkPendingConnection(): void {
        if (root.pendingConnection) {
            Qt.callLater(() => {
                const connected = root.active && root.active.ssid === root.pendingConnection.ssid;
                if (connected) {
                    connectionCheckTimer.stop();
                    immediateCheckTimer.stop();
                    immediateCheckTimer.checkCount = 0;
                    if (root.pendingConnection.callback) {
                        root.pendingConnection.callback({
                            success: true,
                            output: "Connected",
                            error: "",
                            exitCode: 0
                        });
                    }
                    root.pendingConnection = null;
                } else {
                    if (!immediateCheckTimer.running) {
                        immediateCheckTimer.start();
                    }
                }
            });
        }
    }

    function cidrToSubnetMask(cidr: string): string {
        const cidrNum = parseInt(cidr, 10);
        if (isNaN(cidrNum) || cidrNum < 0 || cidrNum > 32) {
            return "";
        }

        const mask = (0xffffffff << (32 - cidrNum)) >>> 0;
        const octet1 = (mask >>> 24) & 0xff;
        const octet2 = (mask >>> 16) & 0xff;
        const octet3 = (mask >>> 8) & 0xff;
        const octet4 = mask & 0xff;

        return `${octet1}.${octet2}.${octet3}.${octet4}`;
    }

    function getWirelessDeviceDetails(interfaceName: string, callback: var): void {
        if (!interfaceName || interfaceName.length === 0) {
            const activeInterface = root.wirelessInterfaces.find(iface => {
                return isConnectedState(iface.state);
            });
            if (activeInterface && activeInterface.device) {
                interfaceName = activeInterface.device;
            } else {
                if (callback)
                    callback(null);
                return;
            }
        }

        executeCommand(["device", "show", interfaceName], result => {
            if (!result.success || !result.output) {
                root.wirelessDeviceDetails = null;
                if (callback)
                    callback(null);
                return;
            }

            const details = parseDeviceDetails(result.output, false);
            root.wirelessDeviceDetails = details;
            if (callback)
                callback(details);
        });
    }

    // Reads the IPv4 configuration (method, address, gateway, DNS, autoconnect)
    // of a connection profile for the ethernet detail page.
    function getIpv4Config(connectionName: string, callback: var): void {
        connectionName = root.profileId(connectionName);
        if (!connectionName || connectionName.length === 0) {
            if (callback)
                callback(null);
            return;
        }

        executeCommand(["-t", "-f", "ipv4.method,ipv4.addresses,ipv4.gateway,ipv4.dns,ipv4.ignore-auto-dns,connection.autoconnect", root.nmcliCommandConnection, "show", connectionName], result => {
            if (!result.success) {
                if (callback)
                    callback(null);
                return;
            }

            const cfg = {
                method: "auto",
                address: "",
                gateway: "",
                dns: "",
                ignoreAutoDns: false,
                autoconnect: true
            };

            const lines = result.output.trim().split("\n");
            for (const line of lines) {
                const idx = line.indexOf(":");
                if (idx < 0)
                    continue;
                const key = line.slice(0, idx).trim();
                const value = line.slice(idx + 1).trim();

                if (key === "ipv4.ignore-auto-dns")
                    cfg.ignoreAutoDns = value === "yes";
                else if (key === "connection.autoconnect")
                    cfg.autoconnect = value !== "no";

                if (value === "" || value === "--")
                    continue;

                if (key === "ipv4.method")
                    cfg.method = value;
                else if (key === "ipv4.addresses")
                    cfg.address = value.split(",")[0].trim();
                else if (key === "ipv4.gateway")
                    cfg.gateway = value;
                else if (key === "ipv4.dns")
                    cfg.dns = value.replace(/;\s*$/, "").split(/[;,]/).map(d => d.trim()).filter(d => d.length > 0).join(", ");
            }

            // Distinguish "automatic + custom DNS only" from plain DHCP.
            if (cfg.method === "auto" && cfg.ignoreAutoDns)
                cfg.method = "auto-dns";

            if (callback)
                callback(cfg);
        });
    }

    // Writes an IPv4 configuration to a connection profile and reactivates it so
    // the change takes effect immediately.
    function setIpv4Config(connectionName: string, config: var, callback: var): void {
        connectionName = root.profileId(connectionName);
        if (!connectionName || connectionName.length === 0) {
            if (callback)
                callback({
                    success: false,
                    output: "",
                    error: "No connection specified",
                    exitCode: -1
                });
            return;
        }

        const dnsList = (config.dns ?? "").split(",").map(d => d.trim()).filter(d => d.length > 0).join(" ");
        let cmd = [root.nmcliCommandConnection, "modify", connectionName];

        if (config.method === "manual") {
            cmd.push("ipv4.method", "manual");
            cmd.push("ipv4.addresses", config.address ?? "");
            cmd.push("ipv4.gateway", config.gateway ?? "");
            cmd.push("ipv4.dns", dnsList);
            cmd.push("ipv4.ignore-auto-dns", "yes");
        } else if (config.method === "auto-dns") {
            // DHCP addressing, custom DNS only.
            cmd.push("ipv4.method", "auto");
            cmd.push("ipv4.addresses", "");
            cmd.push("ipv4.gateway", "");
            cmd.push("ipv4.dns", dnsList);
            cmd.push("ipv4.ignore-auto-dns", "yes");
        } else {
            // Full DHCP: clear manual fields and re-enable auto DNS.
            cmd.push("ipv4.method", "auto");
            cmd.push("ipv4.addresses", "");
            cmd.push("ipv4.gateway", "");
            cmd.push("ipv4.dns", "");
            cmd.push("ipv4.ignore-auto-dns", "no");
        }

        executeCommand(cmd, result => {
            if (!result.success) {
                if (callback)
                    callback(result);
                return;
            }
            // Reactivate so changes take effect immediately.
            executeCommand([root.nmcliCommandConnection, "up", connectionName], upResult => {
                Qt.callLater(() => {
                    refreshOnConnectionChange();
                });
                if (callback)
                    callback(upResult);
            });
        });
    }

    // Reads cumulative since-boot byte counters from sysfs for an interface and
    // returns a human-readable total via the callback.
    // Reads the negotiated link speed (Mbit/s) from sysfs and stores a
    // human-readable form in ethernetSpeed. nmcli `device show` doesn't expose
    // link speed, so sysfs is the root-free source.
    function getEthernetSpeed(interfaceName: string): void {
        if (!interfaceName || interfaceName.length === 0) {
            root.ethernetSpeed = "";
            return;
        }
        speedProc.command = ["sh", "-c", `cat /sys/class/net/${interfaceName}/speed 2>/dev/null`];
        speedProc.running = true;
    }

    function getEthernetDataUsage(interfaceName: string, callback: var): void {
        if (!interfaceName || interfaceName.length === 0) {
            if (callback)
                callback("");
            return;
        }
        dataUsageProc.iface = interfaceName;
        dataUsageProc.cb = callback;
        dataUsageProc.command = ["sh", "-c", `cat /sys/class/net/${interfaceName}/statistics/rx_bytes /sys/class/net/${interfaceName}/statistics/tx_bytes 2>/dev/null`];
        dataUsageProc.running = true;
    }

    function getEthernetDeviceDetails(interfaceName: string, callback: var): void {
        if (!interfaceName || interfaceName.length === 0) {
            const activeInterface = root.ethernetInterfaces.find(iface => {
                return isConnectedState(iface.state);
            });
            if (activeInterface && activeInterface.device) {
                interfaceName = activeInterface.device;
            } else {
                if (callback)
                    callback(null);
                return;
            }
        }

        executeCommand(["device", "show", interfaceName], result => {
            if (!result.success || !result.output) {
                // Transient failure (e.g. nmcli busy during a toggle). Keep the
                // previous details so dependent UI (gateway, IP/DNS) doesn't
                // blink out and back.
                if (callback)
                    callback(root.ethernetDeviceDetails);
                return;
            }

            const details = parseDeviceDetails(result.output, true);
            root.ethernetDeviceDetails = details;
            if (callback)
                callback(details);
        });
    }

    function parseDeviceDetails(output: string, isEthernet: bool): var {
        const details = {
            ipAddress: "",
            gateway: "",
            dns: [],
            subnet: "",
            macAddress: "",
            speed: ""
        };

        if (!output || output.length === 0) {
            return details;
        }

        const lines = output.trim().split("\n");

        for (let i = 0; i < lines.length; i++) {
            const line = lines[i];
            const parts = line.split(":");
            if (parts.length >= 2) {
                const key = parts[0].trim();
                const value = parts.slice(1).join(":").trim();

                if (key.startsWith("IP4.ADDRESS")) {
                    const ipParts = value.split("/");
                    details.ipAddress = ipParts[0] || "";
                    if (ipParts[1]) {
                        details.subnet = cidrToSubnetMask(ipParts[1]);
                    } else {
                        details.subnet = "";
                    }
                } else if (key === "IP4.GATEWAY") {
                    if (value !== "--") {
                        details.gateway = value;
                    }
                } else if (key.startsWith("IP4.DNS")) {
                    if (value !== "--" && value.length > 0) {
                        details.dns.push(value);
                    }
                } else if (key === "GENERAL.HWADDR") {
                    details.macAddress = value;
                }
            }
        }

        return details;
    }

    function refreshOnConnectionChange(): void {
        getNetworks(networks => {
            const newActive = root.active;

            if (newActive && newActive.active) {
                Qt.callLater(() => {
                    if (root.wirelessInterfaces.length > 0) {
                        const activeWireless = root.wirelessInterfaces.find(iface => {
                            return isConnectedState(iface.state);
                        });
                        if (activeWireless && activeWireless.device) {
                            getWirelessDeviceDetails(activeWireless.device, () => {});
                        }
                    }

                    if (root.ethernetInterfaces.length > 0) {
                        const activeEthernet = root.ethernetInterfaces.find(iface => {
                            return isConnectedState(iface.state);
                        });
                        if (activeEthernet && activeEthernet.device) {
                            getEthernetDeviceDetails(activeEthernet.device, () => {});
                        }
                    }
                }, 500);
            } else {
                root.wirelessDeviceDetails = null;
                root.ethernetDeviceDetails = null;
            }

            getWirelessInterfaces(() => {});
            getEthernetInterfaces(() => {
                if (root.activeEthernet && root.activeEthernet.connected) {
                    Qt.callLater(() => {
                        getEthernetDeviceDetails(root.activeEthernet.iface, () => {});
                    }, 500);
                }
            });
        });
    }

    Component.onCompleted: {
        getWifiStatus(() => {});
        getNetworks(() => {});
        loadSavedConnections(() => {});
        getEthernetInterfaces(() => {});

        Qt.callLater(() => {
            if (root.wirelessInterfaces.length > 0) {
                const activeWireless = root.wirelessInterfaces.find(iface => {
                    return isConnectedState(iface.state);
                });
                if (activeWireless && activeWireless.device) {
                    getWirelessDeviceDetails(activeWireless.device, () => {});
                }
            }

            if (root.ethernetInterfaces.length > 0) {
                const activeEthernet = root.ethernetInterfaces.find(iface => {
                    return isConnectedState(iface.state);
                });
                if (activeEthernet && activeEthernet.device) {
                    getEthernetDeviceDetails(activeEthernet.device, () => {});
                }
            }
        }, 2000);
    }

    Component {
        id: commandProc

        CommandProcess {}
    }

    Component {
        id: apComp

        AccessPoint {}
    }

    Component {
        id: ethComp

        EthernetDevice {}
    }

    Component {
        id: physicalCheckProc

        Process {
            id: proc

            property var callback: null

            stdout: StdioCollector {
                id: stdoutCollector
            }

            stderr: StdioCollector {
                id: stderrCollector
            }

            onExited: code => {
                Qt.callLater(() => {
                    const callback = proc.callback;
                    const result = {
                        success: code === 0,
                        output: stdoutCollector.text ?? "",
                        error: stderrCollector.text ?? "",
                        exitCode: code
                    };

                    proc.destroy();
                    callback?.(result);
                });
            }
        }
    }

    Timer {
        id: connectionCheckTimer

        interval: 35000
        onTriggered: {
            if (root.pendingConnection) {
                const connected = root.active && root.active.ssid === root.pendingConnection.ssid;

                if (!connected && root.pendingConnection.callback) {
                    let foundPasswordError = false;
                    for (let i = 0; i < root.activeProcesses.length; i++) {
                        const proc = root.activeProcesses[i];
                        if (proc && proc.stderr && proc.stderr.text) {
                            const error = proc.stderr.text.trim();
                            if (error && error.length > 0) {
                                if (root.isConnectionCommand(proc.cmdArgs)) {
                                    const needsPassword = root.detectPasswordRequired(error);

                                    if (needsPassword && !proc.callbackCalled && root.pendingConnection) {
                                        const pending = root.pendingConnection;
                                        root.pendingConnection = null;
                                        immediateCheckTimer.stop();
                                        immediateCheckTimer.checkCount = 0;
                                        proc.callbackCalled = true;
                                        const result = {
                                            success: false,
                                            output: (proc.stdout && proc.stdout.text) ? proc.stdout.text : "",
                                            error: error,
                                            exitCode: -1,
                                            needsPassword: true
                                        };
                                        if (pending.callback) {
                                            pending.callback(result);
                                        }
                                        if (proc.callback && proc.callback !== pending.callback) {
                                            proc.callback(result);
                                        }
                                        foundPasswordError = true;
                                        break;
                                    }
                                }
                            }
                        }
                    }

                    if (!foundPasswordError) {
                        const pending = root.pendingConnection;
                        const failedSsid = pending.ssid;
                        root.pendingConnection = null;
                        immediateCheckTimer.stop();
                        immediateCheckTimer.checkCount = 0;
                        root.connectionFailed(failedSsid);
                        pending.callback({
                            success: false,
                            output: "",
                            error: "Connection timeout",
                            exitCode: -1,
                            needsPassword: false
                        });
                    }
                } else if (connected) {
                    root.pendingConnection = null;
                    immediateCheckTimer.stop();
                    immediateCheckTimer.checkCount = 0;
                }
            }
        }
    }

    Timer {
        id: immediateCheckTimer

        property int checkCount: 0

        interval: 500
        repeat: true
        triggeredOnStart: false

        onTriggered: {
            if (root.pendingConnection) {
                checkCount++;
                const connected = root.active && root.active.ssid === root.pendingConnection.ssid;

                if (connected) {
                    connectionCheckTimer.stop();
                    immediateCheckTimer.stop();
                    immediateCheckTimer.checkCount = 0;
                    if (root.pendingConnection.callback) {
                        root.pendingConnection.callback({
                            success: true,
                            output: "Connected",
                            error: "",
                            exitCode: 0
                        });
                    }
                    root.pendingConnection = null;
                } else {
                    for (let i = 0; i < root.activeProcesses.length; i++) {
                        const proc = root.activeProcesses[i];
                        if (proc && proc.stderr && proc.stderr.text) {
                            const error = proc.stderr.text.trim();
                            if (error && error.length > 0) {
                                if (root.isConnectionCommand(proc.cmdArgs)) {
                                    const needsPassword = root.detectPasswordRequired(error);

                                    if (needsPassword && !proc.callbackCalled && root.pendingConnection && root.pendingConnection.callback) {
                                        connectionCheckTimer.stop();
                                        immediateCheckTimer.stop();
                                        immediateCheckTimer.checkCount = 0;
                                        const pending = root.pendingConnection;
                                        root.pendingConnection = null;
                                        proc.callbackCalled = true;
                                        const result = {
                                            success: false,
                                            output: (proc.stdout && proc.stdout.text) ? proc.stdout.text : "",
                                            error: error,
                                            exitCode: -1,
                                            needsPassword: true
                                        };
                                        if (pending.callback) {
                                            pending.callback(result);
                                        }
                                        if (proc.callback && proc.callback !== pending.callback) {
                                            proc.callback(result);
                                        }
                                        return;
                                    }
                                }
                            }
                        }
                    }

                    if (checkCount >= 6) {
                        immediateCheckTimer.stop();
                        immediateCheckTimer.checkCount = 0;
                    }
                }
            } else {
                immediateCheckTimer.stop();
                immediateCheckTimer.checkCount = 0;
            }
        }
    }

    Process {
        id: dataUsageProc

        property string iface
        property var cb

        stdout: StdioCollector {
            onStreamFinished: {
                const nums = text.trim().split("\n").map(n => parseInt(n.trim(), 10)).filter(n => !isNaN(n));
                if (nums.length < 2) {
                    if (dataUsageProc.cb)
                        dataUsageProc.cb("");
                    return;
                }
                const human = Units.formatBytes(nums[0] + nums[1]);
                root.ethernetDataUsage = human;
                if (dataUsageProc.cb)
                    dataUsageProc.cb(human);
            }
        }
    }

    Process {
        id: speedProc

        stdout: StdioCollector {
            onStreamFinished: {
                const mbit = parseInt(text.trim(), 10);
                // Disconnected/virtual interfaces report -1 or nothing.
                if (isNaN(mbit) || mbit <= 0) {
                    root.ethernetSpeed = "";
                } else if (mbit >= 1000) {
                    const gbps = mbit / 1000;
                    // TRANSLATORS: %1 = a number
                    root.ethernetSpeed = Tr.tr("%1 Gbps").arg(Number.isInteger(gbps) ? gbps : gbps.toFixed(1));
                } else {
                    // TRANSLATORS: %1 = a number
                    root.ethernetSpeed = Tr.tr("%1 Mbps").arg(mbit);
                }
            }
        }
    }

    Process {
        id: rescanProc

        command: ["nmcli", "dev", root.nmcliCommandWifi, "list", "--rescan", "yes"]
        onExited: root.getNetworks()
    }

    Process {
        id: monitorProc

        running: true
        command: ["nmcli", "monitor"]
        environment: ({
                LANG: "C.UTF-8",
                LC_ALL: "C.UTF-8",
                LANGUAGE: "C.UTF-8"
            })
        stdout: SplitParser {
            onRead: root.refreshOnConnectionChange()
        }
        onExited: monitorRestartTimer.start()
    }

    Timer {
        interval: 15000
        running: true
        repeat: true
        triggeredOnStart: true
        onTriggered: root.refreshConnectivity()
    }

    Timer {
        id: connectivityKick

        interval: 2500
        onTriggered: root.refreshConnectivity()
    }

    Connections {
        function onActiveChanged(): void {
            connectivityKick.restart();
        }

        target: root
    }

    Timer {
        id: monitorRestartTimer

        interval: 2000
        onTriggered: {
            monitorProc.running = true;
        }
    }

    LoggingCategory {
        id: lc

        name: "caelestia.qml.services.nmcli"
        defaultLogLevel: LoggingCategory.Info
    }

    component CommandProcess: Process {
        id: proc

        property var callback: null
        property list<string> cmdArgs: []
        property bool callbackCalled: false
        property int exitCode: 0

        signal processFinished

        environment: ({
                LANG: "C.UTF-8",
                LC_ALL: "C.UTF-8",
                LANGUAGE: "C.UTF-8"
            })

        stdout: StdioCollector {
            id: stdoutCollector
        }

        stderr: StdioCollector {
            id: stderrCollector

            onStreamFinished: {
                const error = text.trim();
                if (error && error.length > 0) {
                    const output = (stdoutCollector && stdoutCollector.text) ? stdoutCollector.text : "";
                    root.handlePasswordRequired(proc, error, output, -1);
                }
            }
        }

        onExited: code => {
            exitCode = code;

            Qt.callLater(() => {
                processFinished();
                proc.destroy();

                if (callbackCalled || !proc.callback)
                    return;

                const output = (stdoutCollector && stdoutCollector.text) ? stdoutCollector.text : "";
                const error = (stderrCollector && stderrCollector.text) ? stderrCollector.text : "";
                const success = exitCode === 0;
                const cmdIsConnection = isConnectionCommand(proc.cmdArgs);

                if (root.handlePasswordRequired(proc, error, output, exitCode))
                    return;

                const needsPassword = cmdIsConnection && root.detectPasswordRequired(error);

                if (!success && cmdIsConnection && root.pendingConnection) {
                    const failedSsid = root.pendingConnection.ssid;
                    root.connectionFailed(failedSsid);
                }

                callbackCalled = true;
                callback({
                    success: success,
                    output: output,
                    error: error,
                    exitCode: proc.exitCode,
                    needsPassword: needsPassword || false
                });
            });
        }
    }

    component AccessPoint: QtObject {
        required property var lastIpcObject
        readonly property string ssid: lastIpcObject.ssid
        readonly property string bssid: lastIpcObject.bssid
        readonly property int strength: lastIpcObject.strength
        readonly property int frequency: lastIpcObject.frequency
        readonly property bool active: lastIpcObject.active
        readonly property string security: lastIpcObject.security
        readonly property bool isSecure: security.length > 0
    }

    component EthernetDevice: QtObject {
        required property var lastIpcObject
        readonly property string iface: lastIpcObject.interface
        readonly property string type: lastIpcObject.type
        readonly property string state: lastIpcObject.state
        readonly property string connection: lastIpcObject.connection
        readonly property bool connected: lastIpcObject.connected
        readonly property string ipAddress: lastIpcObject.ipAddress ?? ""
        readonly property string gateway: lastIpcObject.gateway ?? ""
        readonly property var dns: lastIpcObject.dns ?? []
        readonly property string subnet: lastIpcObject.subnet ?? ""
        readonly property string macAddress: lastIpcObject.macAddress ?? ""
        readonly property string speed: lastIpcObject.speed ?? ""
    }
}
