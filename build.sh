#!/bin/bash
# Builds "LOGO Patcher.app" with every patch found in patches/.
# Usage: ./build.sh            full build into dist/
#        ./build.sh launchers  only the launchers, into build/
set -euo pipefail
cd "$(dirname "$0")"
VERSION="1.3"

# dist/ is published in the repository, so it is built from repository content only.
# --with-siemens-icon adds Siemens' icon (kept locally, see .gitignore) and builds into dist-local/.
ONLY_LAUNCHERS=0; WITH_ICON=0; OUT=dist
for a in "$@"; do
  case "$a" in
    launchers) ONLY_LAUNCHERS=1 ;;
    --with-siemens-icon) WITH_ICON=1; OUT=dist-local ;;
    *) echo "Usage: ./build.sh [launchers] [--with-siemens-icon]"; exit 2 ;;
  esac
done

# Only tools that are part of macOS itself. Placeholders such as git, python3 or strings
# trigger the "install command line developer tools" prompt, so they are refused here.
TOOLS="plutil sed codesign ditto shasum osacompile xattr iconutil"
for t in $TOOLS; do
  p=$(type -P "$t") || { echo "missing tool: $t"; exit 1; }
  if codesign -dv "$p" 2>&1 | grep -q 'xcode_select'; then
    echo "refusing $t: it would trigger the developer tools prompt"; exit 1
  fi
done

get() { plutil -extract "$2" raw -o - "$1/patch.plist"; }
esc() { printf '%s' "$1" | sed -e 's/[&|\\]/\\&/g'; }

build_launcher() {   # $1 = patch folder, $2 = output folder
  local p="$1" out="$2/LOGOComfort.app"
  rm -rf "$out"; mkdir -p "$out/Contents/MacOS" "$out/Contents/Resources"
  sed -e "s|@ID@|$(esc "$(get "$p" id)")|" -e "s|@REVISION@|$(esc "$(get "$p" revision)")|" \
      -e "s|@NAME@|$(esc "$(get "$p" displayName)")|" -e "s|@ARCH@|$(esc "$(get "$p" arch)")|" \
      src/launcher/Info.plist > "$out/Contents/Info.plist"
  plutil -lint -s "$out/Contents/Info.plist"
  cp src/launcher/launch.sh "$out/Contents/MacOS/LOGOComfort"; chmod 755 "$out/Contents/MacOS/LOGOComfort"
  cp "$p/classpath.txt" "$p/jvm-options.txt" "$out/Contents/Resources/"
  # The icon belongs to Siemens and is not in the repository: tools/new-patch.sh copies it from their media.
  if [ "$WITH_ICON" = 1 ]; then
    if [ -f "$p/launcher.icns" ]; then cp "$p/launcher.icns" "$out/Contents/Resources/"
    else echo "note: no launcher.icns in $p, the launcher gets the default icon"; fi
  fi
  printf 'MAIN_CLASS=%q\nDISPLAY_NAME=%q\n' "$(get "$p" mainClass)" "$(get "$p" displayName)" > "$out/Contents/Resources/launcher.conf"
  xattr -cr "$out"
  codesign --force --sign - "$out" 2>/dev/null
  codesign --verify --strict "$out"
}

rm -rf build; mkdir -p build/patches
for p in patches/*/; do
  p="${p%/}"; id=$(get "$p" id)
  [ "$id" = "$(basename "$p")" ] || { echo "$p: id in patch.plist must match the folder name"; exit 1; }
  mkdir -p "build/patches/$id"
  cp "$p/patch.plist" "build/patches/$id/"
  build_launcher "$p" "build/patches/$id"
  echo "built launcher for $id"
done
[ "$ONLY_LAUNCHERS" = 1 ] && exit 0

# --- the patcher app ---
APP="$OUT/LOGO Patcher.app"
rm -rf "$OUT"; mkdir -p "$OUT"
osacompile -o "$APP" src/patcher/main.applescript
RES="$APP/Contents/Resources"
cp src/patcher/patcher.sh "$RES/patcher.sh"; chmod 755 "$RES/patcher.sh"
ditto build/patches "$RES/patches"
I="$APP/Contents/Info.plist"
plutil -replace CFBundleIdentifier -string local.logo-patcher.app "$I"
plutil -replace CFBundleShortVersionString -string "$VERSION" "$I"
plutil -replace CFBundleVersion -string "$VERSION" "$I"
xattr -cr "$APP"
codesign --force --sign - "$APP" 2>/dev/null
codesign --verify --strict "$APP"
ditto -c -k --keepParent "$APP" "$OUT/LOGO-Patcher-$VERSION.zip"
echo "built $APP with $(ls "$RES/patches" | wc -l | tr -d ' ') patch(es)"

# --- the command line patcher: one self-contained file, for device management ---
CLI="$OUT/LOGO Patcher cli"
S=$(mktemp -d); trap 'rm -rf "$S"' EXIT
mkdir "$S/p"; cp src/patcher/patcher.sh "$S/p/"; ditto build/patches "$S/p/patches"; xattr -cr "$S/p"
COPYFILE_DISABLE=1 tar --no-mac-metadata --no-xattrs --uid 0 --gid 0 -czf "$S/p.tgz" -C "$S/p" patcher.sh patches
base64 -b 76 -i "$S/p.tgz" -o "$S/p.b64"
awk 'NR > 1 && /^#/ { sub(/^# ?/, ""); print; next } NR > 1 { exit }' src/cli/cli.sh > "$S/usage.txt"
awk -v ver="$VERSION" -v sha="$(shasum -a 256 "$S/p.b64" | cut -d' ' -f1)" -v usage="$S/usage.txt" -v payload="$S/p.b64" '
  $0 == "@USAGE@"   { while ((getline l < usage) > 0) { gsub(/@VERSION@/, ver, l); print l }; next }
  $0 == "@PAYLOAD@" { while ((getline l < payload) > 0) print l; next }
  { gsub(/@VERSION@/, ver); gsub(/@PAYLOAD_SHA256@/, sha); print }' src/cli/cli.sh > "$CLI"
chmod 755 "$CLI"
sh -n "$CLI"
echo "built $CLI ($(du -k "$CLI" | cut -f1) KB)"

# The published build must not contain Siemens' icon, neither in the app nor packed into the cli.
if [ "$WITH_ICON" = 0 ]; then
  if find "$OUT" -name launcher.icns | grep -q . \
     || sed -n '/^payload()/,/^__LOGO_PAYLOAD__$/p' "$CLI" | sed '1d;$d' | base64 -d | tar -tzf - | grep -q launcher.icns; then
    echo "error: Siemens' icon ended up in $OUT"; exit 1
  fi
fi
