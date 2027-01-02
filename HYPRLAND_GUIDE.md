# Hyprland + Caelestia Shell Guide (Ubuntu 26.04)

> Your **Hyprland + Caelestia** setup is completely isolated from **GNOME**. Switching between **Hyprland** and **Ubuntu (GNOME)** at the GDM login screen will not affect GNOME's dconf settings, icons, fonts, portals, or background services.

---

## 1. Essential Navigation & Keybinds

### Apps & Launchers
| Shortcut | Action |
| :--- | :--- |
| `SUPER` (tap) | Open **Caelestia Launcher** (apps, calculator via `qalc`, commands) |
| `SUPER + T` | Open **Caelestia Terminal** (`kitty` with smooth cursor trail, `Caelestia` ASCII logo + `fastfetch`, Powerline `starship`, `codex` in `PATH`) |
| `CTRL + ALT + T` | Open **Ubuntu GNOME Terminal** (`/usr/bin/gnome-terminal`) |
| `SUPER + W` | Open **Browser** |
| `SUPER + C` | Open **Editor** |
| `SUPER + E` | Open **File Explorer** |
| `CTRL + ALT + V` | Open **Audio Settings** |
| `SUPER + V` | **Clipboard History** (`cliphist` + `fuzzel`) |
| `SUPER + .` | **Emoji Picker** |

### Window Management
| Shortcut | Action |
| :--- | :--- |
| `SUPER + Q` | Close active window |
| `SUPER + F` / `F11` (in apps) | **Normal fullscreen** (instant, no HDR flash or black screen) |
| `SUPER + ALT + F` | **Maximize** (keeps bar & borders visible) |
| `SUPER + ALT + Space` | Toggle floating |
| `SUPER + P` | Pin floating window across workspaces |
| `SUPER + ALT + \` | Picture-in-Picture mode |
| `SUPER + Z` / `SUPER + Left-Click` | Move window |
| `SUPER + X` / `SUPER + Right-Click` | Resize window |
| `SUPER + -` / `SUPER + =` | Decrease / Increase window width |
| `SUPER + SHIFT + -` / `=` | Decrease / Increase window height |
| `CTRL + SUPER + \` | Center floating window |

### Workspaces & Touchpad Gestures
| Shortcut / Gesture | Action |
| :--- | :--- |
| **3-finger swipe Left / Right** | Switch workspaces (`1 ↔ 2 ↔ 3 ...`) |
| **3-finger swipe Up / Down** | Toggle special (scratchpad) workspace |
| **4-finger swipe Down** | Suspend / hibernate |
| `SUPER + 1..9` | Switch to workspace `1..9` |
| `SUPER + ALT + 1..9` | Move window to workspace `1..9` (follow) |
| `SUPER + SHIFT + 1..9` | Move window to workspace `1..9` (silent) |
| `SUPER + Scroll` / `CTRL + SUPER + Left/Right` | Next / Previous workspace |
| `SUPER + S` | Toggle scratchpad (special workspace) |
| `CTRL + SHIFT + Esc` | Toggle System Monitor workspace |
| `SUPER + M` | Toggle Music workspace |
| `SUPER + D` | Toggle Communication workspace |
| `SUPER + R` | Toggle Todo workspace |

### Shell Panels, Display, Night Mode & Power
| Shortcut | Action |
| :--- | :--- |
| `SUPER + N` | Toggle notification / quick-settings sidebar |
| `SUPER + K` | Toggle Caelestia Settings / panels |
| `CTRL + ALT + C` | Clear notifications |
| `Print` | Fullscreen screenshot (copied to clipboard) |
| `SUPER + SHIFT + S` | Region screenshot (with annotation/edit) |
| `CTRL + ALT + R` | Toggle screen recording |
| `SUPER + SHIFT + C` | Color picker (`hyprpicker`) |
| `XF86MonBrightnessUp` / `Down` | Adjust display brightness (`intel_backlight` via `logind`) |
| `SUPER + ALT + N` | Cycle **Night Mode** (6 levels: `Off` → `5800K` → `5200K` → `4600K` → `4000K` → `3500K` → `3000K` → `Off`) |
| `SUPER + SHIFT + N` | Toggle **Night Mode** On/Off (`4600K`) |
| `SUPER + ALT + H` | Manually toggle **HDR / 10-bit mode** on `eDP-1` (`srgb` 8-bit ↔ `hdr` 10-bit) |
| `SUPER + L` | Lock screen |
| `CTRL + ALT + Delete` | Session / Power menu (logout, reboot, shutdown) |

---

## 2. Customization & Settings

### Wallpapers & Colours (GUI or CLI)
- **Add & apply a wallpaper in GUI:** **Settings → Wallpaper & Style → Wallpapers → Browse**.
- **Switch Light/Dark & colour schemes in GUI:** **Settings → Wallpaper & Style → Colours**.
- **Via CLI:**
  ```sh
  caelestia scheme set -m light
  caelestia scheme set -n catppuccin -f latte -m light
  caelestia wallpaper set ~/Pictures/Wallpapers/<filename>
  ```

### Font Sizes & Display Scaling
- **Entire desktop (Chrome, GTK, Qt, Electron):** Add to `~/.config/caelestia/hypr-user.lua` (then run `hyprctl reload`):
  ```lua
  hl.monitor({ output = "", mode = "preferred", position = "auto", scale = 1.2 })
  ```
- **Caelestia shell UI text only:** Edit `~/.config/caelestia/shell.json`:
  ```json
  { "appearance": { "font": { "size": { "scale": 1.15 } } } }
  ```

### Key File Locations
- `~/.config/hypr/` — Hyprland core configs (`hyprland.lua`, `variables.lua`, `hyprland/*.lua`)
- `~/.config/caelestia/` — Personal overrides (`hypr-vars.lua`, `hypr-user.lua`, `config.json`)
- `~/.config/quickshell/caelestia/` — Live Caelestia Quickshell QML files
- `~/.config/kitty/kitty.conf` — Caelestia terminal (smooth cursor trail + blur)
- `~/.config/fish/config.fish` — Fish shell (`PATH`, auto `fastfetch`, `starship`)
- `~/.config/fastfetch/` — `config.jsonc` & `caelestia-logo.txt`
- `~/.config/starship.toml` — Powerline prompt
- `~/.local/bin/caelestia-nightmode` — 6-level Wayland Night Mode script
- `~/.local/bin/caelestia-hdr` — Manual HDR / 10-bit toggle script
