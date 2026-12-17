#!/bin/bash
# Tests the built patcher on throwaway copies. The folder you pass in is never changed.
# Usage: tests/run-tests.sh <unpatched LOGO folder> [<Siemens media folder>]
#   The media folder is the one that contains CDROM_Installers. It enables two extra tests.
set -u
cd "$(dirname "$0")/.."
SRC="${1:?Usage: tests/run-tests.sh <unpatched LOGO folder> [<Siemens media folder>]}"; MEDIA="${2:-}"
ENGINE="$PWD/dist/LOGO Patcher.app/Contents/Resources/patcher.sh"
T=$(mktemp -d); trap 'chmod -R u+w "$T" 2>/dev/null; rm -rf "$T"' EXIT
pass=0; bad=0

ok()    { pass=$((pass + 1)); echo "  ok    $1"; }
nok()   { bad=$((bad + 1));  echo "  FAIL  $1"; }
check() { if [ "$2" = "$3" ]; then ok "$1"; else nok "$1 (expected '$3', got '$2')"; fi; }
fresh() { rm -rf "$T/LOGO Tést 1"; cp -Rpc "$SRC" "$T/LOGO Tést 1"; D="$T/LOGO Tést 1"; }
snap()  { (cd "$1" && { find . -exec stat -f '%N %Sp %z' {} +; find . -type f -print0 | xargs -0 shasum -a 256; } | sort | shasum -a 256 | cut -c1-20); }
run()   { OUT=$("$ENGINE" "$@" 2>&1); RC=$?; R=$(printf '%s\n' "$OUT" | sed -n 's/^RESULT=//p'); }
siemens_launcher() {   # puts Siemens' own launcher into $1, like their setup does
  local z="$MEDIA/CDROM_Installers/Disk1/InstData/Resource1.zip" c="$1/LOGOComfort.app/Contents"
  mkdir -p "$c/MacOS" "$c/Resources"
  unzip -p "$z" '*LOGOComfort.app/Contents/Info.plist' > "$c/Info.plist"
  unzip -p "$z" '*LOGOComfort.app/Contents/MacOS_zg_ia_sf.jar' | bsdtar -xf - -C "$c/MacOS"
  unzip -p "$z" '*LOGOComfort.app/Contents/Resources_zg_ia_sf.jar' | bsdtar -xf - -C "$c/Resources"
  chmod 755 "$c/MacOS/LOGOComfort"
}

# Record every use of a developer tool placeholder: using one would open Apple's install prompt.
mkdir "$T/guard"
for p in /usr/bin/*; do
  if [ -x "$p" ] && LC_ALL=C grep -q 'com.apple.dt.xcode_select.tool-shim' "$p" 2>/dev/null; then
    printf '#!/bin/sh\necho "%s" >> "%s"\nexit 1\n' "$(basename "$p")" "$T/guard.log" > "$T/guard/$(basename "$p")"
  fi
done
chmod +x "$T/guard/"* 2>/dev/null; export PATH="$T/guard:$PATH"
echo "guarding against $(ls "$T/guard" | wc -l | tr -d ' ') developer tool placeholders"

echo "1. Patch and undo, launcher missing"
fresh; before=$(snap "$D")
run status "$D"; check "recognised, not patched" "$R" NOT_PATCHED
run apply "$D";  check "patch installs" "$RC $R" "0 PATCHED"
run status "$D"; check "status says patched" "$R" PATCHED
codesign --verify --strict "$D/LOGOComfort.app" 2>/dev/null; check "launcher seal is valid" "$?" 0
check "only the launcher and the patch record were added" "$(diff -rq "$SRC" "$D" 2>/dev/null | sed 's/.*: //' | sort | tr '\n' ' ')" ".logo-patcher LOGOComfort.app "
run apply "$D";  check "patching twice is harmless" "$RC $R" "0 PATCHED"
run undo "$D";   check "undo works" "$RC $R" "0 UNDONE"
check "folder is identical to before" "$(snap "$D")" "$before"
run undo "$D";   check "second undo is refused" "$RC" 18

echo "2. Damaged launcher"
run apply "$D"; echo x >> "$D/LOGOComfort.app/Contents/Resources/classpath.txt"
run status "$D"; check "damage is noticed" "$R" NEEDS_REPAIR
run apply "$D"; run status "$D"; check "patching again repairs it" "$R" PATCHED

echo "3. Refusals leave the folder untouched"
run apply "$T"; check "folder without LOGO" "$RC" 10
run apply "$T/does not exist"; check "missing folder" "$RC" 10
fresh; printf x >> "$D/lib/classes.jar"; before=$(snap "$D")
run apply "$D"; check "unknown version" "$RC $R" "11 UNSUPPORTED_VERSION"; check "unchanged" "$(snap "$D")" "$before"
fresh; xattr -w com.apple.quarantine "0083;00000000;Test;" "$D/jre/Contents/Home/bin/java"; before=$(snap "$D")
run apply "$D"; check "files with download flag" "$RC" 17; check "unchanged" "$(snap "$D")" "$before"
fresh; chmod 555 "$D"; run apply "$D"; check "write-protected folder" "$RC" 15; chmod 755 "$D"
check "unchanged" "$(diff -rq "$SRC" "$D")" ""
fresh
mkfifo "$T/in"; "$D/jre/Contents/Home/bin/java" -cp "$D/lib/bsh.jar" bsh.Interpreter < "$T/in" >/dev/null 2>&1 & J=$!; exec 9> "$T/in"
perl -e 'select undef,undef,undef,2'; kill -0 $J 2>/dev/null; check "(test program is running)" "$?" 0
run apply "$D"; check "program still open" "$RC" 14; exec 9>&-; kill $J 2>/dev/null; wait $J 2>/dev/null

echo "4. Roll back when the check fails"
fresh; rm "$D/jre/Contents/Home/lib/libjli.dylib"; before=$(snap "$D")
run apply "$D"; check "broken Java is noticed" "$RC $R" "16 CHECK_FAILED"; check "everything was set back" "$(snap "$D")" "$before"

# Only the patch files get the flag here. Starting a flagged patcher would open a macOS warning.
echo "5. Patch files that were downloaded"
fresh; cp -Rp "dist/LOGO Patcher.app/Contents/Resources/patches" "$T/patches"; xattr -rw com.apple.quarantine "0083;00000000;Test;" "$T/patches"
check "(flag is set on the source)" "$(xattr -p com.apple.quarantine "$T/patches/"*/LOGOComfort.app/Contents/MacOS/LOGOComfort)" "0083;00000000;Test;"
LOGO_PATCHES="$T/patches" run apply "$D"; check "patch installs" "$RC $R" "0 PATCHED"
check "launcher exists" "$([ -x "$D/LOGOComfort.app/Contents/MacOS/LOGOComfort" ] && echo yes)" yes
check "launcher does not inherit the download flag" "$(xattr -r "$D/LOGOComfort.app" 2>/dev/null | grep -c quarantine)" 0

if [ -n "$MEDIA" ]; then
  echo "6. With Siemens' own launcher in place (fresh setup)"
  fresh; siemens_launcher "$D"; before=$(snap "$D")
  echo "        Siemens' launcher, macOS says: $(codesign --verify --strict "$D/LOGOComfort.app" 2>&1 | sed 's/.*: //' | head -1)"
  run apply "$D"; check "replaced" "$RC $R" "0 PATCHED"
  run undo "$D";  check "undo brings the original back" "$(snap "$D")" "$before"
    run status "$MEDIA"; check "Siemens setup folder is explained" "$RC $R" "19 SETUP_FOLDER"
  echo "7. Same version for Intel"
  if [ -d "$MEDIA/Mac_x86_64/Application" ]; then run status "$MEDIA/Mac_x86_64/Application"; check "not mixed up with Apple Silicon" "$RC" 11; fi
fi

echo "8. Command line patcher (device management)"
CLI="$PWD/dist/LOGO Patcher cli"
cli() { OUT=$("$CLI" "$@" </dev/null 2>&1); RC=$?; }
has() { case "$OUT" in *"$1"*) echo yes ;; *) echo "no: $OUT" ;; esac; }
H="$T/home"; mkdir -p "$H/Applications"; cp -Rpc "$SRC" "$H/Applications/LOGOComfort_V9.0"
HD="$H/Applications/LOGOComfort_V9.0"; before=$(snap "$HD")
HOME="$H" cli; check "no arguments: patches the default folder" "$RC $(has 'PATCHED ')" "0 yes"
s1=$(cat "$HD/.logo-patcher/state")
HOME="$H" cli; check "second run skips it" "$RC $(has 'ALREADY DONE')" "0 yes"
check "and leaves it alone" "$(cat "$HD/.logo-patcher/state")" "$s1"
HOME="$H" cli status; check "status: patched" "$RC" 0
HOME="$H" cli undo; check "undo" "$RC $(has UNDONE)" "0 yes"
check "folder is identical to before" "$(snap "$HD")" "$before"
HOME="$H" cli undo; check "undo again is harmless" "$RC $(has 'NOTHING TO DO')" "0 yes"
HOME="$H" cli status; check "status: not patched" "$RC" 20
HOME="$T/nobody" cli; check "nothing installed" "$RC" 10
fresh; cli apply --folder "$D"; check "--folder" "$RC" 0
cli --folder="$D" status; check "--folder=" "$RC" 0
cli --folder "$T"; check "--folder without LOGO" "$RC" 10
fresh; printf x >> "$D/lib/classes.jar"; cli --folder "$D"; check "unknown version" "$RC" 11
cli --bogus; check "unknown argument" "$RC" 2
cli --folder; check "--folder without value" "$RC" 2
cli list; check "list shows the default folders" "$(has '~/Applications/LOGOComfort_V9.0')" yes
mkdir -p "$T/users/anna/Applications" "$T/users/ben/Applications" "$T/users/Shared/Applications" "$T/users/carl"
for u in anna ben Shared; do cp -Rpc "$SRC" "$T/users/$u/Applications/LOGOComfort_V9.0"; done
HOME="$T/nobody" LOGO_USERS_DIR="$T/users" cli
check "every user's folder, as when run as root" "$RC $(printf '%s\n' "$OUT" | grep -c '^  PATCHED ')" "0 2"
check "Shared is left out" "$(ls -a "$T/users/Shared/Applications/LOGOComfort_V9.0" | grep -c logo-patcher)" 0
OUT=$(HOME="$H" sh < "$CLI" 2>&1); check "passed in through standard input" "$?" 0
OUT=$(env -i PATH=/usr/bin:/bin HOME="$H" "$CLI" status </dev/null 2>&1); check "minimal environment" "$?" 0
HOME="$H" "$CLI" undo >/dev/null 2>&1 </dev/null; before=$(snap "$HD")
awk 'f == 1 { sub(/A/, "B"); f = 2 } /^payload\(\)/ { f = 1 } { print }' "$CLI" > "$T/damaged"; chmod +x "$T/damaged"
OUT=$(HOME="$H" "$T/damaged" </dev/null 2>&1); check "damaged file is refused" "$? $(has damaged)" "3 yes"
check "and changes nothing" "$(snap "$HD")" "$before"

echo "9. Developer tools prompt"
check "no placeholder was used" "$(sort -u "$T/guard.log" 2>/dev/null | tr '\n' ' ')" ""

echo; echo "$pass passed, $bad failed"; [ "$bad" -eq 0 ]
