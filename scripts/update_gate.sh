#!/bin/bash
# The Stage A gate: programs must live through quitting, a crash and two updates of an ad-hoc signed app, installed from DMGs.
# It uses this account's real login item, so it refuses to run where Scintora is already in use.
# Usage: scripts/update_gate.sh work-folder
set -euo pipefail
cd "$(dirname "$0")/.."
ROOT="$PWD"; mkdir -p "$1"; WORK="$(cd "$1" && pwd)"; APPS="$WORK/Applications"; APP="$APPS/Scintora.app"; SRC="$WORK/source"
SUPPORT="$HOME/Library/Application Support/Scintora"; LABEL=app.scintora.holder
[ ! -e "$SUPPORT" ] || { echo "Scintora is in use by this account." >&2; exit 1; }
say() { echo; echo "## $*"; }; fail() { echo "FAIL: $*"; exit 1; }
json() { python3 -c 'import json,sys; d=json.load(sys.stdin); print(d'"$1"')'; }

say "Three builds"
mkdir -p "$SRC" "$APPS"; BASE="$(sed -n 's/.*number = "\([0-9.]*\)".*/\1/p' Sources/ScintoraCore/Version.swift)"; V=()
rsync -a --exclude .build --exclude .git --exclude dist "$ROOT/" "$SRC/"
for n in 0 1 2; do v="${BASE%.*}.$((${BASE##*.} + n))"; V+=("$v"); sed -i '' "s/number = \"[0-9.]*\"/number = \"$v\"/" "$SRC/Sources/ScintoraCore/Version.swift"; [ -e "$WORK/Scintora-$v.dmg" ] || "$SRC/scripts/bundle.sh" "$WORK" 2>&1 | tail -1; done
GATE="$(cd "$SRC" && swift build -c release --arch arm64 --show-bin-path)/scintora-gate"

install() { # As a person does it: the old app goes, the new one is dragged from the disk.
  local m; m="$(mktemp -d "$WORK/disk.XXXX")"; hdiutil attach -quiet -nobrowse -readonly -mountpoint "$m" "$WORK/Scintora-$1.dmg"; rm -rf "$APP"; ditto "$m/Scintora.app" "$APP"; hdiutil detach -quiet "$m"; rmdir "$m"
  echo "installed $(defaults read "$APP/Contents/Info" CFBundleShortVersionString), helper code $(codesign -dvvv "$APP/Contents/MacOS/scintora-holder" 2>&1 | sed -n 's/^CDHash=//p')"
}
start() { open "$APP"; for _ in $(seq 100); do [ "$("$GATE" agent 2>/dev/null | json '["helper"]' 2>/dev/null)" = "$(shasum -a 256 "$APP/Contents/MacOS/scintora-holder" | cut -c1-16)" ] && { "$GATE" agent; return; }; sleep 0.2; done; fail "the new helper did not answer"; }
seen() { for _ in $(seq 60); do "$GATE" status "$1" | grep -q '"app":"Scintora"' && { echo "the app shows session $1"; return; }; sleep 0.2; done; fail "the app did not connect again"; }
check() { # the same processes, and nothing lost
  local s; for id in "$TOP" "$COUNT"; do s="$("$GATE" status "$id")"; echo "$(echo "$s" | json '["info"]["name"]'): program $(echo "$s" | json '["childPID"]'), holder $(echo "$s" | json '["holderPID"]'), restarts $(echo "$s" | json '["restarts"]'), started $(ps -o lstart= -p "$(echo "$s" | json '["childPID"]')")"; done
  [ "$("$GATE" status "$TOP" | json '["childPID"]')" = "$TOP_PID" ] && kill -0 "$TOP_PID" || fail "the monitor is not the same process"
  [ "$("$GATE" status "$COUNT" | json '["childPID"]')" = "$COUNT_PID" ] && kill -0 "$COUNT_PID" || fail "the counter is not the same process"
  "$GATE" text "$COUNT" | python3 -c 'import re,sys; n=[int(x) for x in re.findall(r"^tick (\d+)$", sys.stdin.read(), re.M)]; assert n and n==list(range(1,len(n)+1)), "lines are missing"; print(f"scrollback: tick 1 to {n[-1]}, none missing"); m=int(sys.argv[1]); assert n[-1]>m, "it stood still"; open(sys.argv[2],"w").write(str(n[-1]))' "$(cat "$WORK/last" 2>/dev/null || echo 0)" "$WORK/last" || fail "scrollback"
  "$GATE" screen "$TOP" | grep -v '^ *$' | head -3 | cut -c1-90
}
quit() { "$GATE" quit; }
trap '"$GATE" quit >/dev/null 2>&1 || true; "$GATE" uninstall >/dev/null 2>&1 || true; rm -rf "$SUPPORT" "$APP"; defaults delete app.scintora.Scintora >/dev/null 2>&1 || true' EXIT
rm -f "$WORK/last"

say "Version ${V[0]}"
install "${V[0]}"; start
MON="$(command -v btop || command -v top)"; TOP="$("$GATE" open Monitor "$MON" | json '["info"]["id"]')"
COUNT="$("$GATE" open Counter /bin/sh -c 'i=0; while :; do i=$((i+1)); echo "tick $i"; sleep 0.1; done' | json '["info"]["id"]')"; sleep 2
TOP_PID="$("$GATE" status "$TOP" | json '["childPID"]')"; COUNT_PID="$("$GATE" status "$COUNT" | json '["childPID"]')"; quit; open "$APP"; sleep 3; echo "monitor: $MON"; check
SHELL_ID="$("$GATE" list | python3 -c 'import json,sys; print([s["info"]["id"] for s in json.load(sys.stdin) if not s["info"]["command"]][0])')"; seen "$SHELL_ID"; "$GATE" type "$SHELL_ID" 'export KEPT=yes; echo first-$((40+2))'

say "Quit"; quit; sleep 2; check
say "Crash"; open "$APP"; sleep 3; seen "$SHELL_ID"; pkill -9 -x Scintora; sleep 1; check
for n in 1 2; do
  say "Update $n: ${V[$((n-1))]} to ${V[$n]}"; open "$APP"; sleep 2; [ $n = 1 ] && quit # the second one replaces the app while it runs
  sleep 1; install "${V[$n]}"; [ $n = 2 ] && { quit; sleep 1; }; start; seen "$SHELL_ID"; check
  "$GATE" type "$SHELL_ID" "echo kept=\$KEPT update-$n"; "$GATE" text "$SHELL_ID" > "$WORK/text"; grep -q "^kept=yes update-$n" "$WORK/text" && grep -q '^first-42' "$WORK/text" || fail "the shell lost its state or its text"; echo "the shell kept its variable and its first output"
  ID="$("$GATE" open "New after $n" /bin/cat | json '["helper"]')"; [ "$ID" = "$(shasum -a 256 "$APP/Contents/MacOS/scintora-holder" | cut -c1-16)" ] || fail "a new session does not use the new helper"; echo "a new session uses the new helper $ID"
done
launchctl print "gui/$(id -u)/$LABEL" | grep -E '^\s(state|program|runs|last exit code)' || true

say "The login item starts the helper again when it is killed, and sessions do not notice"
A="$("$GATE" agent | json '["pid"]')"; kill -9 "$A"; for _ in $(seq 150); do B="$("$GATE" agent 2>/dev/null | json '["pid"]' 2>/dev/null || true)"; [ -n "$B" ] && break; sleep 0.2; done; [ -n "$B" ] && [ "$A" != "$B" ] || fail "the helper did not come back"; echo "helper $A is now $B"; check
say "An idle window"; P="$(pgrep -x Scintora)"; "$GATE" remove "$COUNT" >/dev/null; a="$(ps -o cputime= -p "$P")"; sleep 20; echo "processor time before and after 20 seconds:$a,$(ps -o cputime= -p "$P"); memory $(($(ps -o rss= -p "$P") / 1024)) MB"
say "Removal"; quit; "$GATE" uninstall; sleep 1; if kill -0 "$TOP_PID" 2>/dev/null; then fail "a program is still there"; fi; [ ! -e "$HOME/Library/LaunchAgents/$LABEL.plist" ] || fail "the login item is still there"; pgrep -f 'scintora-holder' && fail "a helper is still there" || true; echo "nothing is left running"
echo; echo "GATE PASSED"
