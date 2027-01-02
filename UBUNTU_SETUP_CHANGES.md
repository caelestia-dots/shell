# Ubuntu 26.04 Setup & Changes Summary

This note documents every change made to run **Hyprland (`0.57.2`) + Caelestia Shell (`2.7.0`)** cleanly on **Ubuntu 26.04.1 LTS** (Intel Meteor Lake-P `i915`, GDM3) while keeping **GNOME** completely isolated.

## 1. Changes Inside This Repo (`/home/srinandhan/shell`)
Only **2 upstream source fixes** are modified in this repository:
- `modules/lock/center/InputField.qml` — Renamed reserved QML keyword `id: char` → `id: charItem` (fixes parse error under Qt `6.10.2`).
- `services/Brightness.qml` — Added `systemd-logind` (`org.freedesktop.login1.Session.SetBrightness`) D-Bus fallback when `brightnessctl` lacks write permissions (non-`video` group users on Ubuntu).

## 2. Live System & Config Changes (Outside This Repo)

### QML Environment & Fonts
- Added `QML_IMPORT_PATH` and `QML2_IMPORT_PATH` (`/usr/local/lib/qt6/qml:/usr/lib/qt6/qml:/usr/lib/x86_64-linux-gnu/qt6/qml`) to `~/.config/environment.d/caelestia.conf`, `~/.config/hypr/hyprland/env.lua`, and `~/.config/uwsm/env`.
- Installed `Material Symbols Rounded` and `Rubik` variable fonts into `~/.local/share/fonts/caelestia/`.

### Strict GNOME / Hyprland Isolation
- Disabled Caelestia's GTK/dconf theme writer in `~/.config/caelestia/config.json` (`"theme": { "targets": { "gtk": false } }`).
- Removed `gsettings set ...` calls from `~/.config/hypr/hyprland/execs.lua`.
- Renamed `~/.config/xdg-desktop-portal/portals.conf` → `hyprland-portals.conf` so portal routing only applies inside Hyprland.
- Added systemd user drop-ins (`ConditionEnvironment=XDG_CURRENT_DESKTOP=Hyprland`) for `hyprpolkitagent.service`, `hypridle.service`, and `hyprpaper.service`.
- Added `~/.config/autostart/gnome-env-sync.desktop` (`OnlyShowIn=GNOME;`) so GNOME always syncs its own `DISPLAY` and `WAYLAND_DISPLAY` into `systemd --user` on login (fixes `Ctrl+Alt+T` in GNOME after switching from Hyprland).
- Restored GNOME defaults (`icon-theme`/`gtk-theme`/`cursor-theme` = `Yaru`, `font-name` = `Ubuntu Sans 11`) and moved Caelestia's old GTK CSS files to `~/.config/gtk-backup/`.

### Hyprland, Shell & Usability Fixes (`~/.config/caelestia/` & `~/.config/quickshell/caelestia/`)
- **Fullscreen (`SUPER + F` / `F11`):** Disabled `render.cm_auto_hdr = 0` and added `no_anim = true` for fullscreen windows in `~/.config/caelestia/hypr-user.lua` to prevent the black-screen HDR flash and wide-color-gamut 10-bit warning.
- **Maximize:** Bound `SUPER + ALT + F` to `hyprctl dispatch fullscreen 1`.
- **3-Finger Swipe:** Set `workspaceSwipeFingers = 3` in `~/.config/caelestia/hypr-vars.lua`.
- **Bluetooth:** Unblocked `rfkill` and updated `modules/nexus/pages/BluetoothPage.qml` to run `rfkill unblock bluetooth` when toggled on.
- **Settings Colour Picker:** Replaced the `"Page under construction"` stub in `modules/nexus/pages/wallandstyle/ColourSelect.qml` with a working Light/Dark + scheme picker.
- **Night Mode (`SUPER + ALT + N` / `SUPER + SHIFT + N`):** Added `~/.local/bin/caelestia-nightmode` with 6 levels (`5800K`–`3000K`, `gammastep -m wayland -P -b 1.0:1.0 -O`).
- **Manual HDR Toggle (`SUPER + ALT + H`):** Added `~/.local/bin/caelestia-hdr` for explicit `srgb` 8-bit ↔ `hdr` 10-bit switching on `eDP-1`.
- **Terminals:** `SUPER + T` opens `kitty` (smooth `cursor_trail`, `fish` with `~/.local/bin` for `codex`, `Caelestia` ASCII logo + `fastfetch`, Powerline `starship`); `CTRL + ALT + T` opens Ubuntu's native `/usr/bin/gnome-terminal`.

See [HYPRLAND_GUIDE.md](HYPRLAND_GUIDE.md) for the complete shortcut and customization guide.
