#!/usr/bin/env bash
# All the repo's tests: dotfiles.bash black-box in a temp repo copy and a temp
# HOME, every profile's dry-run link, and the plugins' own Lua and Node tests.
# On macOS the Omarchy and Waybar tests are skipped: those only run on Linux.
# Usage: ./tests.bash   (exit code 1 if any test fails)
set -uo pipefail
command -v stow >/dev/null || { echo "stow not installed (pacman -S stow, brew install stow)" >&2; exit 1; }
SRC="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)/dotfiles.bash"
T=$(cd -- "$(mktemp -d)" && pwd -P) # macOS: /var is a link
MAC=false
if [[ $(uname -s) == Darwin ]]; then MAC=true; fi
trap 'rm -rf "$T"' EXIT
# Plugin tests run with the real HOME: version-manager shims (mise) refuse to work under a temp one.
REAL_HOME=$HOME REAL_STATE=${XDG_STATE_HOME:-$HOME/.local/state}
export HOME=$T/home XDG_STATE_HOME=$T/state DOTFILES_PROFILE=p
unset XDG_CONFIG_HOME MANGO_INSTANCE_SIGNATURE
C=$HOME/.config R=$T/repo/profiles/p K=$T/repo/common D=$T/repo/dotfiles.bash
fails=0

check() { # name command..
  local name=$1
  shift
  if "$@" >/dev/null 2>&1; then echo "  ok    $name"; else echo "  FAIL  $name"; ((++fails)); fi
}
finish() {
  if ((fails == 0)); then echo "all passed"; exit 0; fi
  echo "$fails failed"
  exit 1
}
links_to() { [[ -L $1 && $(readlink -f "$1") == "$(readlink -f "$2")" ]]; }

fresh() { # repo: p/hypr/a.lua, p/kitty/kitty.conf, p/kitty/README.md; ~/.config/hypr/omarchy.lua is not ours
  # common/: kitty/kitty.conf (the profile overrides it), kitty/theme.conf, git/config (common only), fish/fish_variables (never linked)
  rm -rf "$T/repo" "$HOME"
  mkdir -p "$R/hypr" "$R/kitty" "$C/hypr" "$K/kitty" "$K/git" "$K/fish"
  cp "$SRC" "$D"
  echo a >"$R/hypr/a.lua"
  echo k >"$R/kitty/kitty.conf"
  echo doc >"$R/kitty/README.md"
  echo shared >"$K/kitty/kitty.conf"
  echo theme >"$K/kitty/theme.conf"
  echo g >"$K/git/config"
  echo state >"$K/fish/fish_variables"
  echo stock >"$C/hypr/omarchy.lua"
}

fresh
before=$(find "$HOME" | sort)
"$D" link -n >/dev/null 2>&1
check "link -n changes nothing" test "$before" == "$(find "$HOME" | sort)"
"$D" link >/dev/null
check "link makes a per-file link in an existing dir" links_to "$C/hypr/a.lua" "$R/hypr/a.lua"
check "link leaves an unrelated file alone" test ! -L "$C/hypr/omarchy.lua" -a "$(cat "$C/hypr/omarchy.lua")" == stock
check "link creates a missing dir as a real dir" test -d "$C/kitty" -a ! -L "$C/kitty"
check "link makes a file link in the new dir" links_to "$C/kitty/kitty.conf" "$R/kitty/kitty.conf"
check "a nested README.md is not linked" test ! -e "$C/kitty/README.md"
check "a common file is linked when the profile lacks it" links_to "$C/git/config" "$K/git/config"
check "common fills in next to profile files" links_to "$C/kitty/theme.conf" "$K/kitty/theme.conf"
check "the profile file wins over the common one" links_to "$C/kitty/kitty.conf" "$R/kitty/kitty.conf"
check "fish_variables is never linked" test ! -e "$C/fish/fish_variables"
"$D" link >/dev/null 2>&1
check "link runs again cleanly" links_to "$C/git/config" "$K/git/config"
"$D" unlink >/dev/null
check "unlink removes our links" test ! -e "$C/hypr/a.lua" -a ! -e "$C/kitty/kitty.conf" -a ! -e "$C/git/config" -a ! -e "$C/kitty/theme.conf"
check "unlink keeps the unrelated file" test "$(cat "$C/hypr/omarchy.lua")" == stock
check "unlink keeps the repo files" test -f "$R/hypr/a.lua"

fresh
"$D" link >/dev/null
echo new >"$C/hypr/extra.lua"
"$D" track hypr/extra.lua >/dev/null
check "track moves the file into the repo" test "$(cat "$R/hypr/extra.lua")" == new
check "track links it back" links_to "$C/hypr/extra.lua" "$R/hypr/extra.lua"
check "track refuses a link" bash -c "! '$D' track hypr/extra.lua"
check "track refuses a path outside ~/.config" bash -c "echo x >'$HOME/out'; ! '$D' track '$HOME/out'"

fresh
echo live >"$C/hypr/a.lua"
"$D" adopt >/dev/null
check "adopt pulls the live file into the repo" test "$(cat "$R/hypr/a.lua")" == live
check "adopt links it" links_to "$C/hypr/a.lua" "$R/hypr/a.lua"

fresh
rm "$R/kitty/kitty.conf"
"$D" link >/dev/null
echo mine >"$R/kitty/kitty.conf"
"$D" link >/dev/null 2>&1
check "a new profile file takes over a linked common one" links_to "$C/kitty/kitty.conf" "$R/kitty/kitty.conf"

fresh
"$D" link >/dev/null
mkdir -p "$R/git"
mv "$K/git/config" "$R/git/config"
ln -s "$T/elsewhere" "$C/other"
ln -s ../../../repo/common/gone "$C/kitty/gone"
before=$(find "$HOME" | sort)
"$D" link -n >/dev/null 2>&1 || true
check "link -n leaves broken links alone" test "$before" == "$(find "$HOME" | sort)"
"$D" link >/dev/null 2>&1
check "a file moved from common/ to the profile links again" links_to "$C/git/config" "$R/git/config"
check "link removes a broken link into the repo" test ! -L "$C/kitty/gone"
check "link keeps a broken link that points elsewhere" test -L "$C/other"

fresh
mkdir -p "$C/omarchy"
echo '{"bar":1}' >"$C/omarchy/shell.json"
DOTFILES_HOST=box "$D" snapshot >/dev/null
check "snapshot copies per-machine files to machines/<host>/" test "$(cat "$T/repo/machines/box/omarchy/shell.json")" == '{"bar":1}'
check "snapshot leaves the live file alone" test ! -L "$C/omarchy/shell.json"

fresh
"$D" link >/dev/null
check "doctor passes on a clean link" "$D" doctor
rm "$C/git/config"
check "doctor reports a repo file that is not linked" bash -c "'$D' doctor 2>&1 | grep -q 'not linked: git/config'"
"$D" link >/dev/null
mv "$R/hypr/a.lua" "$R/hypr/b.lua"
check "doctor reports a broken link into the repo" bash -c "'$D' doctor 2>&1 | grep -q 'broken link: .*hypr/a.lua'"
check "doctor fails when something is wrong" bash -c "! '$D' doctor"

fresh
# common.txt: the profile takes only the listed common/ files and folders.
mkdir -p "$K/foot"
echo f >"$K/foot/foot.ini"
printf '# comment\ngit   # a folder\nkitty/theme.conf\n' >"$R/common.txt"
"$D" link >/dev/null 2>&1
check "common.txt links a listed folder" links_to "$C/git/config" "$K/git/config"
check "common.txt links a listed file" links_to "$C/kitty/theme.conf" "$K/kitty/theme.conf"
check "common.txt leaves out the rest, without empty folders" test ! -e "$C/foot"
check "common.txt still lets the profile file win" links_to "$C/kitty/kitty.conf" "$R/kitty/kitty.conf"
check "common.txt is not linked" test ! -e "$C/common.txt"
check "doctor passes with common.txt" "$D" doctor
echo kitty >"$R/common.txt"
"$D" link >/dev/null 2>&1
check "link drops a link that left common.txt" test ! -e "$C/git/config" -a ! -L "$C/git/config"
check "link keeps the one still listed" links_to "$C/kitty/theme.conf" "$K/kitty/theme.conf"
echo kity >"$R/common.txt"
check "link refuses a common.txt entry that does not exist" bash -c "'$D' link 2>&1 | grep -q 'kity'"
check "doctor fails on it too" bash -c "! '$D' doctor"

fresh
touch "$R/.DS_Store" "$K/git/.DS_Store"
"$D" link >/dev/null
check "Finder's .DS_Store is not linked" test ! -e "$C/.DS_Store" -a ! -e "$C/git/.DS_Store"
check "doctor ignores .DS_Store" "$D" doctor

fresh
# macOS, faked with a uname stub; brew records what bootstrap asks for.
mkdir -p "$T/macbin" "$T/repo/profiles/macos/fish"
printf '#!/bin/sh\necho Darwin\n' >"$T/macbin/uname"
printf '#!/bin/sh\necho "brew $*" >>"%s"\n' "$T/brew" >"$T/macbin/brew"
chmod +x "$T/macbin/uname" "$T/macbin/brew"
echo m >"$T/repo/profiles/macos/fish/config.fish"
echo 'stow fish # shell' >"$T/repo/profiles/macos/packages.txt"
mac() { env DOTFILES_PROFILE=auto PATH="$T/macbin:$PATH" "$D" "$@"; }
check "macOS is detected" test "$(mac profile)" == "profile: macos"
mac bootstrap >/dev/null 2>&1
check "bootstrap installs with brew on macOS" grep -qx 'brew install stow fish' "$T/brew"
check "bootstrap links the macOS profile" links_to "$C/fish/config.fish" "$T/repo/profiles/macos/fish/config.fish"

if ! $MAC; then # Omarchy's setup (GNU sed)
  fresh
  # Fake omarchy and hyprctl record what setup runs.
  mkdir -p "$T/bin" "$R/omarchy/plugins"
  for c in omarchy hyprctl; do printf '#!/bin/sh\necho "%s $*" >>"%s"\n' "$c" "$T/cmds" >"$T/bin/$c"; chmod +x "$T/bin/$c"; done
  rm -f "$T/cmds"
  echo custom >"$R/hypr/custom.lua"
  echo stock >"$C/hypr/hyprland.lua"
  "$D" link >/dev/null
  PATH=$T/bin:$PATH "$D" setup >/dev/null 2>&1
  check "setup loads custom.lua from hyprland.lua" grep -q '^dofile(.*/hypr/custom.lua")$' "$C/hypr/hyprland.lua"
  check "setup selects the stock bar" grep -qx 'omarchy bar reset' "$T/cmds"
  check "setup hides the stock bar (bar-off)" grep -qx 'omarchy toggle bar on' "$T/cmds"
fi

fresh
# Fake package installers on PATH record what bootstrap asks for.
mkdir -p "$T/bin"
for c in omarchy-pkg-add omarchy-pkg-aur-add; do printf '#!/bin/sh\necho "%s $*" >>"%s"\n' "$c" "$T/pkgs" >"$T/bin/$c"; chmod +x "$T/bin/$c"; done
printf '#!/bin/sh\necho Linux\n' >"$T/bin/uname"
chmod +x "$T/bin/uname"
rm -f "$T/pkgs"
printf '# comment\nstow fish\naur:bibata-cursor-theme-bin\n' >"$R/packages.txt"
PATH=$T/bin:$PATH "$D" bootstrap >/dev/null 2>&1
check "bootstrap installs the profile's packages" grep -qx 'omarchy-pkg-add stow fish' "$T/pkgs"
check "bootstrap installs AUR packages apart" grep -qx 'omarchy-pkg-aur-add bibata-cursor-theme-bin' "$T/pkgs"
check "bootstrap links the profile" links_to "$C/hypr/a.lua" "$R/hypr/a.lua"
check "packages.txt is not linked" test ! -e "$C/packages.txt"

# ---- the real repo -------------------------------------------------------
REPO=$(dirname -- "$SRC")
for p in "$REPO"/profiles/*/; do
  p=$(basename "$p")
  [[ -d $REPO/profiles/$p/nix ]] && continue # deployed by home-manager, not stow
  check "profile $p links cleanly (dry run)" env HOME="$T/dry-$p" DOTFILES_PROFILE="$p" "$SRC" link -n
done
if command -v fish >/dev/null; then
  while IFS= read -r f; do
    check "${f#"$REPO"/} parses" fish --no-config -n "$f"
  done < <(find "$REPO/common/fish" "$REPO"/profiles/*/fish -name '*.fish' 2>/dev/null)
else
  echo "  skip  fish syntax (fish not installed)"
fi
# Waybar on MangoWM: wm.sh turns mmsg's JSON into hyprctl's. The stub answers as
# MangoWM 0.18.2 does: a 1.5-scaled laptop (sizes are logical) and a monitor above it.
WB=$REPO/common/waybar/scripts
mkdir -p "$T/mango"
cat >"$T/mango/mmsg" <<'SH'
#!/bin/sh
case "$*" in
  "get cursorpos") echo '{"x":100.5,"y":1090.25,"monitor":"eDP-1"}' ;;
  "get all-monitors") echo '{"monitors":[{"name":"eDP-1","active":true,"x":0,"y":1080,"width":1920,"height":1200,"scale":1.5,"active_tags":[2]},{"name":"DP-2","active":false,"x":0,"y":0,"width":1920,"height":1080,"scale":1,"active_tags":[1,3]}]}' ;;
  "get all-tags") echo '{"all_tags":[{"monitor":"eDP-1","tags":[{"index":1,"is_active":false,"client_count":2},{"index":2,"is_active":true,"client_count":0}]},{"monitor":"DP-2","tags":[{"index":5,"is_active":false,"client_count":1}]}]}' ;;
  "get focusing-client") cat "$MANGO_CLIENT" ;;
  dispatch*) echo "$*" >>"$MANGO_LOG"; echo '{"success":true}' ;;
  *) echo "unexpected: $*" >>"$MANGO_LOG"; exit 1 ;;
esac
SH
chmod +x "$T/mango/mmsg"
mango() { env MANGO_INSTANCE_SIGNATURE=x MANGO_LOG="$T/mango/log" MANGO_CLIENT="$T/mango/client" PATH="$T/mango:$PATH" "$@"; }
if command -v jq >/dev/null; then
  check "mango monitors: logical size, so scale 1, with the active tag" test \
    "$(mango "$WB/wm.sh" monitors | jq -c '.[0] | [.name, .y, .width, .height, .scale, .transform, .focused, .activeWorkspace.id]')" == '["eDP-1",1080,1920,1200,1,0,true,2]'
  check "mango peek zone finds the bar on the scaled monitor" test "$(mango "$WB/peek.sh" zone)" == bar
  echo '{"appid":"firefox","is_fullscreen":true}' >"$T/mango/client"
  check "mango fullscreen window counts as fullscreen" test "$(mango "$WB/wm.sh" activewindow)" == '{"fullscreen":2,"tags":[]}'
  mkdir -p "$T/mango/run"
  if ! $MAC; then # peek.sh show needs bash 5
    # peek.sh's own fullscreen check: a show over a game must not signal the bar.
    mango_shows() {
      rm -f "$T/mango/sig"
      mango env XDG_RUNTIME_DIR="$T/mango/run" WAYBAR_PEEK_SIGNAL="echo >>'$T/mango/sig'" WAYBAR_PEEK_MAX=0 "$WB/peek.sh" show
      grep -q USR1 "$T/mango/sig" 2>/dev/null
    }
    mango_hides() { ! mango_shows; }
    check "mango peek doesn't show over a fullscreen window" mango_hides
    echo '{"appid":"steam_app_730","is_fullscreen":false}' >"$T/mango/client"
    check "mango peek doesn't show over a borderless Steam game" mango_hides
    echo '{"appid":"firefox","is_fullscreen":false}' >"$T/mango/client"
    check "mango peek shows over a normal window" mango_shows
    echo '{"error":"no focused client"}' >"$T/mango/client"
    check "mango peek shows with no window" mango_shows
  fi
  slots() { mango env WAYBAR_OUTPUT_NAME="$1" "$WB/workspaces.sh" state | mango "$WB/workspaces.sh" render | jq -r 'if .class | type == "array" then "\(.text):\(.class[1])" else "label:\(.text)" end' | tr '\n' ' '; }
  check "mango bar shows tags 1-9, no group label and no 10" test "$(slots eDP-1)" == \
    "label: 1:occupied 2:active 3:empty 4:empty 5:empty 6:empty 7:empty 8:empty 9:empty :empty "
  check "mango bar shows its own monitor's tags" test "$(slots DP-2)" == \
    "label: 1:active 2:empty 3:empty 4:empty 5:occupied 6:empty 7:empty 8:empty 9:empty :empty "
  rm -f "$T/mango/log"
  mango env WAYBAR_OUTPUT_NAME=DP-2 "$WB/workspaces.sh" focus 4
  check "mango clicking a tag views it on the bar's monitor" test "$(cat "$T/mango/log")" == "dispatch viewcrossmon,4,DP-2"
  # Super + click only drags windows on Hyprland: nothing to switch off here.
  rm -f "$T/mango/log"
  echo hover >"$T/mango/run/waybar-peek"
  mango env XDG_RUNTIME_DIR="$T/mango/run" WAYBAR_PEEK_SIGNAL=: WAYBAR_PEEK_DRAG="echo >>'$T/mango/log'" "$WB/peek.sh" tick
  check "mango peek tick leaves window dragging alone" test ! -e "$T/mango/log"
else
  echo "  skip  Waybar on MangoWM (jq not installed)"
fi
check "bar signals also reach NixOS's wrapped Waybar" bash -c ". '$WB/wm.sh'; echo .waybar-wrapped | grep -qxE \"\$waybar_proc\" && echo waybar | grep -qxE \"\$waybar_proc\""

if $MAC; then
  echo "  skip  Omarchy and Waybar tests (Linux only)"
  finish
fi
# Waybar scripts (common/waybar): peek.sh with a stub that logs signals, workspaces.sh render on fake hyprctl JSON.
# config.jsonc maps USR1 to show and USR2 to hide, so the last signal is the bar's state.
export XDG_RUNTIME_DIR=$T/run WAYBAR_PEEK_SIGNAL="echo >>'$T/sig'" WAYBAR_PEEK_FULLSCREEN=false WAYBAR_PEEK_MAX=1 \
  WAYBAR_PEEK_ZONE="cat '$T/zone'" # the cursor: edge, bar or out
echo out >"$T/zone"
mkdir -p "$XDG_RUNTIME_DIR"
bar() { test "$(tail -n1 "$T/sig" 2>/dev/null)" == "$1"; }
check "waybar config maps SIGUSR1 to show, SIGUSR2 to hide" \
  test "$(grep -cE '"on-sigusr1": "show"|"on-sigusr2": "hide"' "$REPO/common/waybar/config.jsonc")" -eq 2
rm -f "$T/sig"
"$WB/peek.sh" show
check "peek show shows the bar" bar USR1
"$WB/peek.sh" hide
"$WB/peek.sh" hide
check "peek hide hides the bar, even twice" bar USR2
# A quick tap: the release's hide runs while the show is still checking fullscreen.
WAYBAR_PEEK_FULLSCREEN="sleep 0.3; false" "$WB/peek.sh" show &
sleep 0.1
"$WB/peek.sh" hide
wait
check "peek tap released before the show leaves the bar hidden" bar USR2
"$WB/peek.sh" show
"$WB/peek.sh" hide
sleep 0.5
"$WB/peek.sh" show
sleep 0.7 # past the first peek's safety hide
check "peek safety hide of an old peek leaves a new one shown" bar USR1
sleep 0.6 # past the second peek's safety hide
check "peek hides itself after WAYBAR_PEEK_MAX" bar USR2
n=$(wc -l <"$T/sig")
WAYBAR_PEEK_FULLSCREEN=true "$WB/peek.sh" show
check "peek does not show over fullscreen" test "$(wc -l <"$T/sig")" -eq "$n"
# Hover: a release (or the safety hide) with the cursor on the bar leaves it
# shown; a tick with the cursor off it hides it.
echo bar >"$T/zone"
"$WB/peek.sh" show
"$WB/peek.sh" hide
check "peek release with the cursor on the bar keeps it shown" bar USR1
"$WB/peek.sh" tick
check "peek tick with the cursor still on the bar keeps it shown" bar USR1
echo out >"$T/zone"
"$WB/peek.sh" tick
check "peek tick after the cursor leaves the bar hides it" bar USR2
echo bar >"$T/zone"
"$WB/peek.sh" show
sleep 1.3 # past the safety hide
check "peek safety hide with the cursor on the bar keeps it shown" bar USR1
echo out >"$T/zone"
"$WB/peek.sh" tick
check "peek bar kept by the safety hide hides when the cursor leaves" bar USR2
# Edge reveal: two ticks in a row on the top edge show the bar.
echo edge >"$T/zone"
"$WB/peek.sh" tick
check "peek one tick on the top edge doesn't show the bar" bar USR2
"$WB/peek.sh" tick
check "peek resting on the top edge shows the bar" bar USR1
echo bar >"$T/zone"
"$WB/peek.sh" tick
check "peek edge-shown bar stays while the cursor is on it" bar USR1
echo out >"$T/zone"
"$WB/peek.sh" tick
check "peek edge-shown bar hides when the cursor leaves" bar USR2
echo edge >"$T/zone"
n=$(wc -l <"$T/sig")
WAYBAR_PEEK_FULLSCREEN=true "$WB/peek.sh" tick
WAYBAR_PEEK_FULLSCREEN=true "$WB/peek.sh" tick
check "peek edge doesn't show over fullscreen" test "$(wc -l <"$T/sig")" -eq "$n"
# The real fullscreen check, on fake `hyprctl -j activewindow` JSON: the edge
# skips a fullscreen window or a game, and still shows over anything else.
edge_shows() { # activewindow-json
  echo "$1" >"$T/window"
  echo out >"$T/zone"
  "$WB/peek.sh" tick # hides a bar the previous case showed
  echo edge >"$T/zone"
  : >"$T/sig"
  env -u WAYBAR_PEEK_FULLSCREEN WAYBAR_PEEK_WINDOW="cat '$T/window'" "$WB/peek.sh" tick
  env -u WAYBAR_PEEK_FULLSCREEN WAYBAR_PEEK_WINDOW="cat '$T/window'" "$WB/peek.sh" tick
  bar USR1
}
edge_hides() { ! edge_shows "$1"; }
check "peek edge shows over a tiled window that fills the monitor" \
  edge_shows '{"fullscreen":0,"at":[0,0],"size":[1920,1080],"tags":["firefox-based-browser*"]}'
check "peek edge shows with no window" edge_shows '{}'
check "peek edge shows over a tag that only starts with game" edge_shows '{"fullscreen":0,"tags":["gamepad*"]}'
check "peek edge doesn't show over a fullscreen window" edge_hides '{"fullscreen":2,"tags":[]}'
check "peek edge doesn't show over a borderless game (rule tag game*)" edge_hides '{"fullscreen":0,"tags":["game*"]}'
check "peek edge doesn't show over a game tagged by dispatch (game)" \
  edge_hides '{"fullscreen":0,"tags":["steam-game","game"]}'
# A tick while Super is held changes nothing: the release decides.
echo out >"$T/zone"
"$WB/peek.sh" show
"$WB/peek.sh" tick
check "peek tick while Super is held keeps the bar shown" bar USR1
"$WB/peek.sh" hide
# An open bar menu (menu.sh's pid in waybar-peek.menu) keeps the bar shown.
sleep 30 &
echo $! >"$XDG_RUNTIME_DIR/waybar-peek.menu"
echo bar >"$T/zone"
"$WB/peek.sh" show
echo out >"$T/zone" # the cursor moves down into the menu
"$WB/peek.sh" hide
"$WB/peek.sh" tick
check "peek keeps the bar shown while a bar menu is open" bar USR1
kill $!
"$WB/peek.sh" tick
check "peek hides the bar once the menu closes with the cursor off it" bar USR2
rm -f "$XDG_RUNTIME_DIR/waybar-peek.menu"
# Super + click window drag: off while the cursor is on the shown bar, so the
# click reaches the bar; back on once the bar hides or the cursor leaves.
export WAYBAR_PEEK_DRAG="echo >>'$T/drag'"
rm -f "$T/drag" "$XDG_RUNTIME_DIR/waybar-peek.drag"
drag_is() { test "$(tail -n1 "$T/drag" 2>/dev/null)" == "$1"; }
echo out >"$T/zone"
"$WB/peek.sh" show
echo bar >"$T/zone"
"$WB/peek.sh" tick
check "peek turns the window drag off with the cursor on the shown bar" drag_is off
"$WB/peek.sh" tick
check "peek doesn't repeat an unchanged drag setting" test "$(wc -l <"$T/drag")" -eq 1
echo out >"$T/zone"
"$WB/peek.sh" tick
check "peek turns the window drag back on once the cursor leaves" drag_is on
echo bar >"$T/zone"
"$WB/peek.sh" hide
echo out >"$T/zone"
"$WB/peek.sh" tick
echo bar >"$T/zone"
"$WB/peek.sh" tick
check "peek leaves the window drag on over a hidden bar" drag_is on
unset WAYBAR_PEEK_DRAG
unset WAYBAR_PEEK_SIGNAL WAYBAR_PEEK_FULLSCREEN WAYBAR_PEEK_MAX WAYBAR_PEEK_ZONE
# menu.sh placement: fuzzel stubbed to print its placement arguments. Short
# entries give the 28-column minimum: 28 * 7.2 (whole px) + 2 * 14 + 2 = 231 px wide.
cat >"$T/fz" <<'SH'
#!/bin/sh
while [ $# -gt 0 ]; do
  case $1 in --output | --x-margin | --y-margin) printf '%s ' "$2" ;; esac
  shift
done
SH
chmod +x "$T/fz"
menu_at() { # cursor-x -> "output x-margin y-margin"
  printf 'a\nb\n' | WAYBAR_MENU_CURSOR="{\"x\":$1,\"y\":10}" WAYBAR_MENU_FUZZEL="$T/fz" \
    WAYBAR_MENU_MONITORS='[{"name":"L","x":-1920,"y":0,"width":1920,"height":1080,"scale":1,"transform":0},{"name":"R","x":0,"y":0,"width":2560,"height":1440,"scale":1,"transform":0}]' \
    "$WB/menu.sh" --index | sed 's/ $//'
}
check "menu opens centred under the clicked spot" test "$(menu_at 1280)" == "R 1164 30"
check "menu near the right edge stays on screen" test "$(menu_at 2550)" == "R 2325 30"
check "menu opens on the clicked monitor, kept on it" test "$(menu_at -1910)" == "L 4 30"
check "menu mid-way on a monitor left of the origin" test "$(menu_at -960)" == "L 844 30"
# Open and close: a menu held open by a fuzzel stub that waits.
printf '#!/bin/sh\nexec sleep 30\n' >"$T/fzwait"
chmod +x "$T/fzwait"
menu_open() { # id: open a menu in the background, return once it is open
  echo a | WAYBAR_MENU_FUZZEL="$T/fzwait" WAYBAR_MENU_CURSOR=null "$WB/menu.sh" --id "$1" >/dev/null &
  menu_pid=$!
  for _ in {1..50}; do [[ $(cat "$XDG_RUNTIME_DIR/waybar-peek.menu" 2>/dev/null) == "$menu_pid $1" ]] && pgrep -P $menu_pid >/dev/null && return; sleep 0.05; done
}
menu_is() { # open|closed
  local pid
  read -r pid _ 2>/dev/null <"$XDG_RUNTIME_DIR/waybar-peek.menu"
  if [[ -n ${pid:-} ]] && kill -0 "$pid" 2>/dev/null; then [[ $1 == open ]]; else [[ $1 == closed ]]; fi
}
menu_open wifi
check "menu clicking its module again only closes it" bash -c "! '$WB/menu.sh' --claim wifi"
check "menu closed by its module's second click" menu_is closed
menu_open wifi
check "menu another module's click goes on to open its own" "$WB/menu.sh" --claim bluetooth
check "menu another module's click closes the open one first" menu_is closed
menu_open wifi
first=$menu_pid
menu_open bluetooth
check "menu opening one closes the other" bash -c "menu_is() { :; }; ! kill -0 $first 2>/dev/null"
click() { # cursor-x cursor-y zone
  WAYBAR_MENU_CURSOR="{\"x\":$1,\"y\":$2}" WAYBAR_PEEK_ZONE="echo $3" WAYBAR_MENU_CLAIM_WAIT=0.2 \
    WAYBAR_MENU_LAYERS='{"R":{"levels":{"3":[{"namespace":"waybar","x":0,"y":0,"w":2560,"h":26},{"namespace":"waybar-menu","x":1000,"y":30,"w":300,"h":200}]}}}' \
    "$WB/menu.sh" --click
}
click 1100 100 out
check "menu a click inside the menu leaves it open" menu_is open
click 1100 10 bar &
sleep 0.1
"$WB/menu.sh" --claim tailscale
wait
check "menu a module click on the bar is left to the module" bash -c "[[ ! -s '$XDG_RUNTIME_DIR/waybar-peek.menu' ]] || ! kill -0 \$(cut -d' ' -f1 '$XDG_RUNTIME_DIR/waybar-peek.menu')"
menu_open wifi
click 1500 10 bar
check "menu a click on the bar outside any module closes it" menu_is closed
menu_open wifi
click 600 700 out
check "menu a click outside it closes it" menu_is closed
# --refresh: the menu opens at once; when the scan prints a different list it
# reopens with it, an unchanged list doesn't reopen it, and closing it stops the scan.
printf '#!/bin/sh\ncat >>"%s/fzin"; echo -- >>"%s/fzin"\nexec sleep 30\n' "$T" "$T" >"$T/fzlog"
chmod +x "$T/fzlog"
menu_refresh() { # scan-command
  rm -f "$T/fzin"
  printf 'a\tA\nscanning\tS\n' | WAYBAR_MENU_FUZZEL="$T/fzlog" WAYBAR_MENU_CURSOR=null \
    "$WB/menu.sh" --id wifi --refresh "$1" >/dev/null &
  menu_pid=$!
}
menu_refresh "sleep 0.3; printf 'a\tA\nb\tB\n'"
sleep 0.15
check "menu with a scan opens before the scan ends" test "$(cat "$T/fzin")" == "$(printf 'a\tA\nscanning\tS\n--')"
sleep 0.6
check "menu reopens with the scan's list" test "$(cat "$T/fzin")" == "$(printf 'a\tA\nscanning\tS\n--\na\tA\nb\tB\n--')"
"$WB/menu.sh" --claim wifi
menu_refresh "sleep 0.3; printf 'a\tA\nscanning\tS\n'"
sleep 0.8
check "menu is not reopened when the scan finds nothing new" test "$(grep -c -- -- "$T/fzin")" -eq 1
"$WB/menu.sh" --claim wifi
menu_refresh "exec sleep 7.25"
sleep 0.2
check "menu clicking its module during the scan closes it" bash -c "! '$WB/menu.sh' --claim wifi && ! kill -0 $menu_pid 2>/dev/null"
check "menu closed during the scan stops the scan" bash -c "! pgrep -f '^sleep 7.25' >/dev/null"
# --popup (Quickshell, stubbed to log its placement and wait): opens in the same
# place a fuzzel menu would, and the same icon or another module closes it.
printf '#!/bin/sh\necho "$WAYBAR_POPUP $WAYBAR_POPUP_OUTPUT $WAYBAR_POPUP_X $WAYBAR_POPUP_Y" >"%s/qsin"\nexec sleep 30\n' "$T" >"$T/qs"
chmod +x "$T/qs"
popup() { # id cursor-x
  WAYBAR_MENU_QS="$T/qs" WAYBAR_MENU_CURSOR="{\"x\":$2,\"y\":10}" \
    WAYBAR_MENU_MONITORS='[{"name":"R","x":0,"y":0,"width":2560,"height":1440,"scale":1,"transform":0}]' \
    "$WB/menu.sh" --popup "$1" &
  menu_pid=$!
  for _ in {1..50}; do [[ -s $T/qsin && $(cat "$XDG_RUNTIME_DIR/waybar-peek.menu" 2>/dev/null) == "$menu_pid $1" ]] && return; sleep 0.05; done
}
rm -f "$T/qsin"
popup tailscale 2550
check "popup opens under the click, kept on screen (360 px wide)" test "$(cat "$T/qsin")" == "tailscale R 2196 30"
check "popup closes on a second click on its icon" bash -c "! '$WB/menu.sh' --claim tailscale && ! kill -0 $menu_pid 2>/dev/null"
popup wifi 1280
"$WB/menu.sh" --claim bluetooth
check "popup closes when another module opens its menu" bash -c "! kill -0 $menu_pid 2>/dev/null"
# bluetooth.sh panel with a stub bluetoothctl: connected, then paired, then
# named new devices before unnamed ones; battery read from "Battery Percentage".
mkdir -p "$T/btbin"
cat >"$T/btbin/bluetoothctl" <<'SH'
#!/bin/sh
case "$1 $2" in
  "show ") printf 'Controller AA (public)\n\tPowered: yes\n' ;;
  "devices ") printf 'Device 11:11 Zed Mouse\nDevice 22:22 22-22\nDevice 33:33 Buds\nDevice 44:44 Alpha\n' ;;
  "info 11:11") printf '\tName: Zed Mouse\n\tIcon: input-mouse\n\tPaired: yes\n\tConnected: no\n' ;;
  "info 22:22") printf '\tIcon: \n\tPaired: no\n\tConnected: no\n' ;;
  "info 33:33") printf '\tName: Buds\n\tIcon: audio-headset\n\tPaired: yes\n\tConnected: yes\n\tBattery Percentage: 0x5a (90)\n' ;;
  "info 44:44") printf '\tName: Alpha\n\tPaired: no\n\tConnected: no\n' ;;
esac
SH
chmod +x "$T/btbin/bluetoothctl"
check "bluetooth panel orders connected, paired, named new, unnamed" test \
  "$(PATH="$T/btbin:$PATH" "$WB/bluetooth.sh" panel | jq -r '[.devices[].name] | join(",")')" == "Buds,Zed Mouse,Alpha,22:22"
check "bluetooth panel reads power and battery" test \
  "$(PATH="$T/btbin:$PATH" "$WB/bluetooth.sh" panel | jq -r '"\(.powered) \(.devices[0].battery) \(.devices[1].battery)"')" == "true 90 null"
popup bluetooth 1280
check "popup opens for Bluetooth too" test "$(cat "$T/qsin")" == "bluetooth R 1100 30"
"$WB/menu.sh" --claim bluetooth
# tailscale.sh menu entries, with a stub tailscale.
mkdir -p "$T/tsbin"
printf '#!/bin/sh\ncat "%s/ts.json"\n' "$T" >"$T/tsbin/tailscale"
chmod +x "$T/tsbin/tailscale"
ts_list() { PATH="$T/tsbin:$PATH" "$WB/tailscale.sh" --list | tr '\n' '|'; }
echo '{"BackendState":"Stopped"}' >"$T/ts.json"
check "tailscale menu offers only turning it on when stopped" test "$(ts_list)" == "󰐥  Turn Tailscale on|"
check "tailscale bar icon is the dim mark when stopped" bash -c "PATH='$T/tsbin:$PATH' '$WB/tailscale.sh' icon | grep -q '/icons/tailscale-off.png$'"
cat >"$T/ts.json" <<'JSON'
{"BackendState":"Running","ExitNodeStatus":{"ID":"n2"},"Peer":{
 "a":{"ID":"n1","DNSName":"zed.ts.net.","OS":"linux","Online":false,"ExitNodeOption":false,"TailscaleIPs":["fd7a::1","100.1.1.1"]},
 "b":{"ID":"n2","DNSName":"exit.ts.net.","OS":"linux","Online":true,"ExitNodeOption":true,"TailscaleIPs":["100.2.2.2"]}}}
JSON
check "tailscale bar icon is the bright mark when running" test -f "$(PATH="$T/tsbin:$PATH" "$WB/tailscale.sh" icon | grep '/icons/tailscale-on.png$')"
check "tailscale menu lists exit nodes and machines, online first" test "$(ts_list)" == \
  "󰐥  Turn Tailscale off|󰈂  Stop using the exit node|󰈂  Exit node: exit  ✓|󰍹  exit  100.2.2.2  linux|󰶐  zed  100.1.1.1  linux|"
# volume.sh, with a stub pactl: the default output (60%, headphones) drives the
# bar; the popup lists outputs, real inputs (no monitors) and app streams.
mkdir -p "$T/pabin"
cat >"$T/pabin/pactl" <<'SH'
#!/bin/sh
case "$*" in
  "-f json info") echo '{"default_sink_name":"hp","default_source_name":"mic"}' ;;
  "-f json list sinks") echo '[{"index":1,"name":"hdmi","description":"HDMI Audio Output","mute":false,"volume":{"front-left":{"value":32768}},"properties":{"node.nick":"LG TV","device.icon_name":"audio-card"}},{"index":2,"name":"hp","description":"USB Headset","mute":false,"volume":{"front-left":{"value":39322},"front-right":{"value":39322}},"properties":{}}]' ;;
  "-f json list sources") echo '[{"index":3,"name":"hp.monitor","description":"Monitor of USB Headset","monitor_source":"hp","mute":false,"volume":{},"properties":{}},{"index":4,"name":"mic","description":"Built-in Audio Microphones Input","monitor_source":"","mute":true,"volume":{"mono":{"value":65536}},"properties":{}}]' ;;
  "-f json list sink-inputs") echo '[{"index":9,"mute":false,"volume":{"front-left":{"value":98304}},"properties":{"application.name":"Firefox","media.name":"Video"}}]' ;;
  *) echo "pactl $*" >>"$PACTL_LOG" ;;
esac
SH
chmod +x "$T/pabin/pactl"
vol() { PACTL_LOG="$T/pactl" PATH="$T/pabin:$PATH" "$WB/volume.sh" "$@"; }
check "volume bar shows the default output's level and headphone icon" test "$(vol bar)" == '{"text":"󰋋 60%","class":"on"}'
check "volume panel lists outputs, real inputs and app streams" test "$(vol panel | jq -c '[[.sinks[] | [.label, .glyph, .default]], [.sources[] | [.label, .default, .muted]], [.streams[] | [.label, .volume]]]')" == \
  '[[["LG TV","󰍹",false],["USB Headset","󰋋",true]],[["Microphone",true,true]],[["Firefox",1.5]]]'
rm -f "$T/pactl"
vol volume stream 9 120
vol mute-all # the output is still audible, so this mutes both
check "volume actions reach pactl" test "$(tr '\n' '|' <"$T/pactl")" == \
  "pactl set-sink-input-volume 9 120%|pactl set-sink-mute @DEFAULT_SINK@ 1|pactl set-source-mute @DEFAULT_SOURCE@ 1|"
check "volume popup slider ignores the scroll wheel" bash -c "! grep -q 'onWheel:' '$REPO/common/waybar/popup/VolumeSlider.qml'"
# Waybar exits when style.css fails to load. Files are linked one by one, so an
# @import'ed file can be missing from ~/.config/waybar after a pull.
check "waybar style.css imports no other file" bash -c "! grep -q '@import' '$REPO/common/waybar/style.css'"
# hypr.lua's autostart (run with stub waybar and notify-send): Waybar's exit 1 (style.css
# doesn't parse) restarts it without the style; being killed (143) restarts nothing.
if command -v lua >/dev/null; then
  autostart=$(lua - "$REPO/common/waybar/hypr.lua" <<'EOF'
local cmd
local any
any = setmetatable({}, { __index = function() return any end, __call = function() return any end })
hl = setmetatable({ exec_cmd = function(c) cmd = cmd or c end, dsp = any },
  { __index = function() return function() end end })
dofile(arg[1]); io.write(cmd)
EOF
)
  mkdir -p "$T/wbin"
  printf '#!/bin/sh\necho "waybar $*" >>"%s/wb"\n[ "$1" = -s ] || exit "$WAYBAR_EXIT"\n' "$T" >"$T/wbin/waybar"
  printf '#!/bin/sh\necho notified >>"%s/wb"\n' "$T" >"$T/wbin/notify-send"
  printf '#!/bin/sh\nexit 1\n' >"$T/wbin/pgrep" # a real running Waybar would skip the autostart
  chmod +x "$T/wbin/waybar" "$T/wbin/notify-send" "$T/wbin/pgrep"
  wb_run() { rm -f "$T/wb"; WAYBAR_EXIT=$1 PATH="$T/wbin:$PATH" sh -c "$autostart"; cat "$T/wb"; }
  check "waybar with a broken style.css restarts unstyled and notifies" \
    test "$(wb_run 1 | tr '\n' '|')" == "waybar |notified|waybar -s /dev/null|"
  check "waybar killed is not restarted" test "$(wb_run 143 | tr '\n' '|')" == "waybar |"
else
  echo "  skip  waybar autostart (lua not installed)"
fi
ws() { # mode json -> the label and each slot's class, one per line, joined by |
  printf '%s' "$2" | "$WB/workspaces.sh" "$1" | jq -r 'if .class | type == "array" then .class[1] else .text end' | tr '\n' '|'
}
# Monitor M is on group 2, slot 4 (no windows); g2 slot 7 has windows; slot 1 of group 1
# and N's g2 slot 2 must not count. With "mon" empty, the focused monitor (N) is shown.
wsjson='{"mon":"M","monitors":[{"name":"M","focused":false,"activeWorkspace":{"id":-7,"name":"g2-b0-4"}},{"name":"N","focused":true,"activeWorkspace":{"id":11,"name":"11"}}],"all":[{"id":1,"name":"1","monitor":"M","windows":1},{"id":-7,"name":"g2-b0-4","monitor":"M","windows":0},{"id":-8,"name":"g2-b0-7","monitor":"M","windows":2},{"id":-9,"name":"g2-b1-2","monitor":"N","windows":1}]}'
check "workspaces shows the bar's monitor's group and its slots" \
  test "$(ws render "$wsjson")" == "G2|empty|empty|empty|active|empty|empty|occupied|empty|empty|empty|"
check "workspaces falls back to the focused monitor" \
  test "$(ws render "${wsjson/'"mon":"M"'/'"mon":""'}")" == "G1|active|empty|empty|empty|empty|empty|empty|empty|empty|empty|"
check "workspaces panel lists every group with its windows" \
  test "$(printf '%s' "$wsjson" | "$WB/workspaces.sh" panel - | jq -c '[.active, [.groups[] | [.group, .windows, .slots]]]')" == '[2,[[1,1,[1]],[2,2,[7]],[3,0,[]]]]'
mkdir -p "$T/wscache" && printf '%s\n' '{"text":"1"}' '{"text":"2"}' >"$T/wscache/waybar-ws.M"
check "workspaces slot N prints line N of its monitor's slots" \
  test "$(XDG_RUNTIME_DIR=$T/wscache WAYBAR_OUTPUT_NAME=M "$WB/workspaces.sh" slot 2)" == '{"text":"2"}'

# The audio popup's slider (Qt Quick), when qmltestrunner is installed.
qmltest=$(command -v qmltestrunner6 qmltestrunner /usr/lib/qt6/bin/qmltestrunner 2>/dev/null | head -n1)
if [[ -n $qmltest ]]; then
  check "volume slider: arrow keys snap to 5% and survive a rebuild" \
    env QT_QPA_PLATFORM=offscreen "$qmltest" -input "$REPO/common/waybar/popup/tests/tst_volume_slider.qml"
else
  echo "  skip  volume slider keys (qmltestrunner not installed)"
fi

for t in "$REPO"/profiles/*/omarchy/plugins/*/test_*; do
  name="$(basename "$(dirname "$t")")/$(basename "$t")"
  case $t in
    *.lua) run=lua ;;
    *.js) run=node ;;
    *) continue ;;
  esac
  if command -v "$run" >/dev/null; then
    check "$name" env HOME="$REAL_HOME" XDG_STATE_HOME="$REAL_STATE" bash -c "cd '$(dirname "$t")' && $run '$t'"
  else
    echo "  skip  $name ($run not installed)"
  fi
done

finish
