#!/usr/bin/env bash
# Test package selection and clipboard images without touching the live system.
set -euo pipefail
bin=$(cd "$(dirname "$0")/../assets/menu/bin" && pwd)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp" XDG_CONFIG_HOME="$tmp/.config" XDG_DATA_HOME="$tmp/.local/share"
export XDG_RUNTIME_DIR="$tmp/run" XDG_CACHE_HOME="$tmp/cache" PATH="$tmp/bin:$PATH"
mkdir -p "$tmp/bin" "$XDG_RUNTIME_DIR"
# Only expose test doubles to package commands, including sudo.
cat > "$tmp/bin/mock" <<'FAKE'
#!/bin/bash
case $1 in
  -Slqa|-Slq|-Qq) printf 'one\ntwo\n' ;;
  --multi) while read -r name; do echo "$name"; done; exit "${CANCEL:-0}" ;;
  *) echo "${0##*/} $*" > "$HOME/command" ;;
esac
FAKE
chmod +x "$tmp/bin/mock"
for tool in pacman sudo fzf paru; do ln -s mock "$tmp/bin/$tool"; done
check_package() {
    rm -f "$HOME/command"
    PATH="$tmp/bin" "$bin/menu-pkg" "$1"
    grep -Fxq "$2" "$HOME/command"
}
check_package install 'sudo pacman -S --needed -- one two'
check_package remove 'sudo pacman -Rns -- one two'
check_package aur 'paru -S --needed -- aur/one aur/two'
ln -s mock "$tmp/bin/yay"
check_package aur 'yay -S --needed -- aur/one aur/two'
rm "$HOME/command"
CANCEL=130 PATH="$tmp/bin" "$bin/menu-pkg" remove || [[ $? == 130 ]]
[[ ! -e $HOME/command ]]

cat > "$tmp/bin/cliphist" <<'FAKE'
#!/bin/bash
printf 'image'
exit "${FAIL:-0}"
FAKE
printf '#!/bin/bash\necho "$1" >"$HOME/opened"\n' > "$tmp/bin/xdg-open"
chmod +x "$tmp/bin/"{cliphist,xdg-open}
if FAIL=1 "$bin/menu-clipboard-image" open 1 png; then exit 1; fi
[[ ! -e $HOME/opened ]]
"$bin/menu-clipboard-image" open 1 png
file=$(<"$HOME/opened")
[[ $(stat -c %a "$file") == 600 ]]
touch -d '2 hours ago' "$file"
"$bin/menu-clipboard-image" create >/dev/null
[[ ! -e $file ]]
# A failing decoder may have already written a partial entry.
printf '#!/bin/bash\ncat >"$HOME/copied"\n' > "$tmp/bin/wl-copy"
chmod +x "$tmp/bin/wl-copy"
echo original > "$HOME/copied"
if FAIL=1 "$bin/menu-clipboard-image" restore 2; then exit 1; fi
grep -qx original "$HOME/copied"
"$bin/menu-clipboard-image" restore 2
[[ $(<"$HOME/copied") == image ]]
printf '#!/bin/bash\nprintf "%%s" "$FULL_URL"\n' > "$tmp/bin/cliphist"
export FULL_URL="https://example.org/$(printf '%0300d' 1)?key=123"
"$bin/menu-clipboard-image" url 3
[[ $(<"$HOME/opened") == "$FULL_URL" ]]
if FULL_URL=file:///tmp/example "$bin/menu-clipboard-image" url 3; then exit 1; fi

# Preserve both the terminal path and an argument with spaces.
printf '#!/bin/bash\nprintf "%%s\\n" "$@"\n' > "$tmp/bin/test terminal"
chmod +x "$tmp/bin/test terminal"
args=$(CAELESTIA_TERMINAL_ARGS="$tmp/bin/test terminal"$'\x1fMy profile' "$bin/menu-term-exec" -- true)
[[ $args == $'My profile\n-e\ntrue' ]]
echo 'Launcher helper tests passed'
