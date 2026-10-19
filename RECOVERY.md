# Recovery guide

Work branch: `developer` (never `main`, it mirrors upstream). Known-good checkpoint: tag `stable-2026-10-12`.

## 1. Shell crashed or looks broken: restart

```
pkill quickshell
cd /mnt/Windows/CODEING/PROJECTS/shell
direnv reload                # rebuilds plugin and sets CAELESTIA_LIB_DIR / QML2_IMPORT_PATH
quickshell -n -p . > /tmp/qs.log 2>&1 &
grep -aE 'ERROR|Failed' /tmp/qs.log
```

## 2. Roll back to the stable checkpoint

```
git status                    # stash or commit anything you want to keep first
git stash -u
git checkout stable-2026-10-12     # inspect only
git checkout developer && git reset --hard stable-2026-10-12   # discards later commits
```

Safer: `git checkout -b fix-from-stable stable-2026-10-12`.

## 3. Desktop frozen: input dead, screen still alive

Clicks and keys do nothing but the clock keeps ticking. The machine is fine.
**Never power off.**

```
CTRL + SUPER + ALT + R        # touches shell.qml, the dev loop restarts the shell
```

Two different faults look identical from the outside, and `~/coco-debug.log`
tells them apart — check it first, before assuming which one you hit:

| In the log | What it means |
|---|---|
| heartbeat still being written through the freeze | a stuck Hyprland focus grab is swallowing input; the shell itself is healthy |
| heartbeat stops dead | the QML event loop is blocked; the last line written names the code that blocked it |

A stopped heartbeat means nothing in the shell runs any more — no timers, no
input, no IPC — but the compositor keeps showing the last frame, which is why
the clock appears to tick on another monitor while Coco is frozen. Animations
already on the screen keep running; nothing new starts.

### Stuck grab (heartbeat keeps writing)

A grab goes bad when it is activated for a window whose layer surface is not
mapped yet, so keep `HyprlandFocusGrab.active` gated on the window actually
being visible, never on the same bool that drives `visible`:

```qml
// right: the surface exists before hyprland is given the grab
active: win.visible && win.open
```

This was blamed for the Coco freezes on 2026-10-15..19 and fixed in `7f2cfcb5`;
the chat and the ask box took the grab ~100ms before their surface was mapped.
Whether that was ever the real cause is still unproven — see below.

### Blocked event loop (heartbeat stops)

Something on the main thread never returned. Causes seen or found so far:

- an endless `while` loop — `dropFrom(-1)` looped forever because
  `removeMessage` ignores a negative index, fixed in `2bff53e5` and checked by
  `scripts/test-dropfrom.js`
- a blocking call in a QML binding, where the block runs the instant the
  binding re-evaluates

A freeze of this kind hit on 2026-10-19 20:28 while running `/clear` in the
chat: the heartbeat stopped mid-command and `lastSession.json` was never
written, so the block landed inside `clearMessages()` — before `saveChat()`,
which on its own writes the file in microseconds. Assigning `messageIDs = []`
re-evaluates every binding that depends on it, synchronously, and the chat's
empty state is one of them. **Not yet root-caused**; `Bit.dbg()` lines now
bracket each step of that path so the next occurrence names the statement.

## 4. Common failures

| Symptom | Fix |
|---|---|
| `Quickshell was built against Qt X but system has Qt Y` / random crashes after `pacman -Syu` | `paru -S --rebuild quickshell-git qt6-m3shapes-git`, then `rm -rf build && direnv reload` |
| `module "M3Shapes" is not installed` | `paru -S qt6-m3shapes-git` |
| Icons or sidebar glyphs blank | `paru -S ttf-material-symbols-variable ttf-rubik-vf ttf-cascadia-code-nerd && fc-cache -f`, restart shell |
| CMake: `aubio` not found | `sudo pacman -S aubio` |
| CMake: `cava` not found | `paru -S libcava` |
| Plugin build is broken or stale | `rm -rf build && direnv reload` |
| Launcher cannot start apps | `paru -S app2unit` |
| External-monitor brightness does nothing | `paru -S ddcutil` |
| No temperature readings | `sudo pacman -S lm_sensors` |
| Input dead, screen still rendering | `CTRL + SUPER + ALT + R`, see section 3 |
| Calendar says `auth failed: Failed to get token` | Re-authenticate the `gws` CLI |

## 5. Install everything in one go

```
sudo pacman -S aubio
paru -S libcava qt6-m3shapes-git quickshell-git app2unit ddcutil lm_sensors \
        ttf-material-symbols-variable ttf-rubik-vf ttf-cascadia-code-nerd
```

## 6. Logs

- Live log if started as above: `/tmp/qs.log`
- Quickshell keeps logs under `/run/user/1000/quickshell/by-id/*/log.qslog` (wiped on reboot)
- `~/.local/state/caelestia/dev.log` is truncated every time the dev loop starts, so it is
  useless after a reboot; for anything that needs a reboot to recover, log to a file in `$HOME`
