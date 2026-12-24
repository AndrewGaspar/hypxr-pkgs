#!/bin/bash

# omarchy-xr-default and the session it selects, in a throwaway home directory.

set -euo pipefail

ROOT=$(realpath "${BASH_SOURCE[0]%/*}/..")
package="$ROOT/pkgbuilds/hypxrland-omarchy"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

fail() {
  echo "FAIL: $1" >&2
  exit 1
}

home="$work/home"
entry="$home/.local/share/wayland-sessions/hyprland.desktop"
launcher="$home/.local/share/hypxrland/session/start-hyprland"
fishfood="$home/.local/share/hypxrland/fishfood-session-inner"
mkdir -p "$home" "$work/bin"

toggle() {
  env -i PATH=/usr/bin HOME="$home" HYPXRLAND_SESSION_INNER="$work/bin/inner" \
    bash "$package/omarchy-xr-default" "$@"
}

script() {
  printf '#!/bin/bash\n%s\n' "$2" >"$1"
  chmod +x "$1"
}

# The toggle
[[ $(toggle) == "off:"* ]] || fail "a fresh home is not off"
toggle on 2>/dev/null && fail "on worked without the packaged session"
script "$work/bin/inner" 'echo packaged'
toggle on >/dev/null
[[ $(toggle status) == "on:"* ]] || fail "on is not reported"
grep -qx "Exec=$launcher" "$entry" || fail "the entry does not run the launcher"
! grep -q '^TryExec' "$entry" || fail "TryExec would make uwsm refuse the login"
[[ $("$launcher") == "packaged" ]] || fail "the launcher skipped the packaged session"

toggle fishfood 2>/dev/null && fail "fishfood worked without its launcher"
[[ $(toggle status) == "on:"* ]] || fail "a refused fishfood changed the mode"
script "$fishfood" 'echo fishfood'
toggle fishfood >/dev/null
[[ $(toggle status) == "fishfood:"* ]] || fail "fishfood is not reported"
[[ $("$launcher") == "fishfood" ]] || fail "the launcher skipped fishfood"
rm "$fishfood"
[[ $("$launcher") == "packaged" ]] || fail "a missing fishfood did not fall back"
grep -qx 'exec /usr/bin/start-hyprland' "$launcher" || fail "no stock fallback"

toggle off >/dev/null
[[ ! -e $entry ]] || fail "off left the entry"
toggle off >/dev/null || fail "off is not idempotent"

mkdir -p "${entry%/*}"
echo "[Desktop Entry]" >"$entry"
for action in on off; do
  toggle "$action" 2>/dev/null && fail "$action touched an entry it did not write"
  [[ $(<"$entry") == "[Desktop Entry]" ]] || fail "$action changed a foreign entry"
done
rm "$entry"

# uwsm must accept the entry over the system one, and load its Hyprland support
uwsm_modules=/usr/share/uwsm/modules
if [[ -d $uwsm_modules/uwsm ]] && /usr/bin/python3 -c 'import xdg' 2>/dev/null; then
  toggle on >/dev/null
  result=$(env -i PATH=/usr/bin HOME="$home" PYTHONPATH="$uwsm_modules" PYTHONDONTWRITEBYTECODE=1 \
    /usr/bin/python3 -c '
import os, re
from uwsm.main import find_entries, entry_parser_by_ids, entry_action_keys
entry = find_entries("wayland-sessions", parser=entry_parser_by_ids,
  parser_args={"match_entry_id": "hyprland.desktop", "match_entry_action": None})[0]
program = entry_action_keys(entry)["Exec"][0]
print(program, re.sub("(^[^a-zA-Z]|[^a-zA-Z0-9_])+", "_", os.path.basename(program)).lower())')
  [[ $result == "$launcher start_hyprland" ]] || fail "uwsm resolved: $result"
  [[ -f /usr/share/uwsm/plugins/start_hyprland.sh ]] || fail "uwsm has no start_hyprland support"
  echo "uwsm accepts the entry"
else
  echo "skip: uwsm is not installed, entry lookup not checked"
fi

# The packaged session
script "$work/bin/stock" 'echo "stock xr=${HYPXRLAND_SESSION:-0} args=$*"'
script "$work/bin/setup" 'exit 1'
script "$work/bin/good" 'exit 0'
script "$work/bin/broken" 'exit 127'
inner() {
  env -i PATH=/usr/bin HOME="$home" HYPXRLAND_STOCK_START="$work/bin/stock" \
    HYPXRLAND_SETUP="$work/bin/setup" HYPXRLAND_COMPOSITOR="$1" \
    bash "$package/session-inner" 2>/dev/null
}
config="$home/.config/hypr/hyprland-xr.lua"
[[ $(inner "$work/bin/good") == "stock xr=0 args=" ]] || fail "no config did not start stock"
mkdir -p "${config%/*}"
touch "$config"
[[ $(inner "$work/bin/good") == "stock xr=1 args=--path $work/bin/good -- --config $config" ]] ||
  fail "a working build did not start XR"
for compositor in broken missing; do
  [[ $(inner "$work/bin/$compositor") == "stock xr=0 args=" ]] || fail "$compositor build did not start stock"
done

echo "XR default tests passed"
