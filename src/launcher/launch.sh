#!/bin/bash
# Launcher for LOGO!Soft Comfort on macOS, installed by LOGO Patcher.
# Replaces the launcher shipped by Siemens, whose code signature is incomplete.
# Version-specific settings are in ../Resources: jvm-options.txt, classpath.txt, launcher.conf

CONTENTS="$(cd "$(dirname "$0")/.." && pwd -P)"
INSTALL="$(cd "$CONTENTS/../.." && pwd -P)"
RES="$CONTENTS/Resources"
JAVA="$INSTALL/jre/Contents/Home/bin/java"
LOGDIR="$HOME/Library/Logs/LOGOComfort"
LOG="$LOGDIR/launcher.log"          # holds the last start only

fail() {
  echo "ERROR: $1" >> "$LOG"
  /usr/bin/osascript - "$1" <<'OSA' >/dev/null 2>&1
on run argv
  display alert "LOGO!Soft Comfort" message (item 1 of argv) as critical
end run
OSA
  exit 1
}

mkdir -p "$LOGDIR"
echo "$(date '+%Y-%m-%d %H:%M:%S') start from $INSTALL" > "$LOG"

. "$RES/launcher.conf"              # MAIN_CLASS, DISPLAY_NAME

[ -x "$JAVA" ] || fail "Java not found: $JAVA
Keep LOGOComfort.app inside the LOGO!Soft Comfort folder. Use an alias to start it from elsewhere."
cd "$INSTALL" || fail "Cannot open folder: $INSTALL"

opts=()
while IFS= read -r line || [ -n "$line" ]; do
  case "$line" in ''|'#'*) ;; *) opts+=("$line") ;; esac
done < "$RES/jvm-options.txt"

[ -f "$RES/launcher.icns" ] && opts+=("-Xdock:icon=$RES/launcher.icns")

cp=""
while IFS= read -r line || [ -n "$line" ]; do
  case "$line" in ''|'#'*) ;; *) cp="${cp:+$cp:}$line" ;; esac
done < "$RES/classpath.txt"

exec "$JAVA" "${opts[@]}" "-Xdock:name=$DISPLAY_NAME" \
  -cp "$cp" "$MAIN_CLASS" "$@" >> "$LOG" 2>&1
