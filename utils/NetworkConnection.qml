pragma Singleton

import QtQuick
import Caelestia.I18n
import qs.services

/**
 * NetworkConnection
 *
 * Centralized utility for network connection logic. Provides a single source of truth
 * for connecting to wireless networks, eliminating code duplication across
 * controlcenter components and bar popouts.
 *
 * Usage:
 * ```qml
 * import qs.utils
 *
 * // With Session object (controlcenter)
 * NetworkConnection.handleConnect(network, session);
 *
 * // Without Session object (bar popouts) - provide password dialog callback
 * NetworkConnection.handleConnect(network, null, (network) => {
 *     // Show password dialog
 *     root.passwordNetwork = network;
 *     root.showPasswordDialog = true;
 * });
 * ```
 */
QtObject {
    id: root

    /**
     * Handle network connection with automatic disconnection if needed.
     * If there's an active network different from the target, disconnects first,
     * then connects to the target network.
     *
     * @param network The network object to connect to (must have ssid property)
     * @param session Optional Session object (for controlcenter - must have network property with showPasswordDialog and pendingNetwork)
     * @param onPasswordNeeded Optional callback function(network) called when password is needed (for bar popouts)
     * @param onResult Optional callback function(result) called once the attempt has ended ({success, needsPassword, error})
     */
    function handleConnect(network, session, onPasswordNeeded, onResult): void {
        if (!network) {
            return;
        }

        if (Nmcli.active && Nmcli.active.ssid !== network.ssid) {
            // Wait for the disconnect to finish instead of racing it
            Nmcli.disconnectFromNetwork(() => root.connectToNetwork(network, session, onPasswordNeeded, onResult));
        } else {
            root.connectToNetwork(network, session, onPasswordNeeded, onResult);
        }
    }

    /**
     * Connect to a wireless network.
     * Handles both secured and open networks, checks for saved profiles,
     * and shows password dialog if needed.
     *
     * @param network The network object to connect to (must have ssid, isSecure, bssid properties)
     * @param session Optional Session object (for controlcenter - must have network property with showPasswordDialog and pendingNetwork)
     * @param onPasswordNeeded Optional callback function(network) called when password is needed (for bar popouts)
     * @param onResult Optional callback function(result) called once the attempt has ended ({success, needsPassword, error})
     */
    function connectToNetwork(network, session, onPasswordNeeded, onResult): void {
        if (!network) {
            return;
        }

        const finish = result => {
            if (onResult)
                onResult(result);
        };

        const askForPassword = () => {
            if (Nmcli.pendingConnection) {
                Nmcli.connectionCheckTimer.stop();
                Nmcli.immediateCheckTimer.stop();
                Nmcli.immediateCheckTimer.checkCount = 0;
                Nmcli.pendingConnection = null;
            }

            if (session && session.network) {
                session.network.showPasswordDialog = true;
                session.network.pendingNetwork = network;
            } else if (onPasswordNeeded) {
                onPasswordNeeded(network);
            }
            finish({
                success: false,
                needsPassword: true,
                error: ""
            });
        };

        // A failed attempt must not leave a saved network behind that never connected. nmcli creates the profile
        // before it knows whether the connection works, so one that did not exist before is removed again.
        const discardIfNew = (hadProfile, result) => {
            if (!result.success && !hadProfile)
                Nmcli.checkAndDeleteConnection(network.ssid, Nmcli.securityFamily(network.security), () => Nmcli.getNetworks(() => {}));
        };

        // No usable saved profile. A WPA network needs its password first, so ask for it without calling nmcli:
        // nothing is saved until the user has entered one. Other secured networks try a fresh connect.
        const connectNew = () => {
            if (Nmcli.securityFamily(network.security) === "psk") {
                askForPassword();
                return;
            }
            Nmcli.connectToNetworkWithPasswordCheck(network.ssid, network.isSecure, result => {
                if (result.needsPassword) {
                    askForPassword();
                } else {
                    discardIfNew(false, result);
                    finish(result);
                }
            }, network.bssid);
        };

        if (!Nmcli.wifiEnabled) {
            finish({
                success: false,
                needsPassword: false,
                error: Tr.tr("Wi-Fi is turned off")
            });
            return;
        }

        if (!network.isSecure) {
            const hadProfile = !!Nmcli.profileFor(network);
            Nmcli.connectToNetwork(network.ssid, "", network.bssid, result => {
                discardIfNew(hadProfile, result);
                finish(result);
            });
            return;
        }

        if (Nmcli.profileFor(network)) {
            // Activate the stored profile. If NetworkManager has no usable secret for it, ask for the password
            // instead of failing silently.
            Nmcli.connectSavedProfile(network, result => {
                if (result.noProfile)
                    connectNew();
                else if (result.needsPassword)
                    askForPassword();
                else
                    finish(result);
            });
        } else {
            connectNew();
        }
    }

    /**
     * Connect to a wireless network with a provided password.
     * Used by password dialogs when the user has already entered a password.
     *
     * @param network The network object to connect to (must have ssid, bssid properties)
     * @param password The password to use for connection
     * @param onResult Optional callback function(result) called with connection result
     */
    function connectWithPassword(network, password, onResult): void {
        if (!network) {
            return;
        }

        Nmcli.connectToNetwork(network.ssid, password || "", network.bssid || "", onResult || null);
    }
}
