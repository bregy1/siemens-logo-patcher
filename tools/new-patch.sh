#!/bin/bash
# Drafts a patch for a new LOGO!Soft Comfort version.
# Usage: tools/new-patch.sh <installed LOGO folder> <Siemens media folder> [<version>]
#   <installed LOGO folder>  as created by the Siemens setup, e.g. ~/Applications/LOGOComfort_V9.1
#   <Siemens media folder>   the one that contains CDROM_Installers
#   <version>                only needed if it cannot be read from the installation
# Reads from both folders, writes only to patches/<version>-mac-<chip>/ (or $OUT).
set -euo pipefail
cd "$(dirname "$0")/.."
[ $# -ge 2 ] || { sed -n '2,8s/^# \{0,1\}//p' "$0"; exit 2; }
IN="$1"; ZIP="$2/CDROM_Installers/Disk1/InstData/Resource1.zip"; JAVA="jre/Contents/Home/bin/java"
for f in "$IN/lib/classes.jar" "$IN/$JAVA" "$ZIP"; do
  [ -f "$f" ] || { echo "Not found: $f"; echo "If Siemens changed the folder layout, src/launcher/launch.sh and src/patcher/patcher.sh need a look first."; exit 1; }
done

VERSION="${3:-$(sed -n 's/^PRODUCT_VERSION_NUMBER=//p' "$IN/UninstallerData/installvariables.properties" 2>/dev/null | tr -d '\r' | head -1)}"
[ -n "$VERSION" ] || { echo "Version not found, please add it as third argument."; exit 1; }
case "$(file -b "$IN/$JAVA")" in *arm64*) ARCH=arm64 ;; *x86_64*) ARCH=x86_64 ;; *) echo "Unknown chip type"; exit 1 ;; esac
ID="$VERSION-mac-$ARCH"; DIR="${OUT:-patches}/$ID"
[ -e "$DIR" ] && { echo "$DIR exists already. Nothing was changed."; exit 1; }

PL=$(unzip -p "$ZIP" '*LOGOComfort.app/Contents/Info.plist' | tr -d '\r')
[ -n "$PL" ] || { echo "Siemens' launcher settings not found in Resource1.zip"; exit 1; }
list() { printf '%s\n' "$PL" | awk -v k="<key>$1</key>" 'index($0, k) { f = 1; next } f && /<\/array>/ { exit } f' | sed -n 's/^[[:space:]]*<string>\(.*\)<\/string>.*/\1/p'; }
MAIN=$(printf '%s\n' "$PL" | awk '/<key>lax.main.class<\/key>/ { f = 1; next } f' | sed -n 's/^[[:space:]]*<string>\(.*\)<\/string>.*/\1/p' | head -1)
SHORT=$(echo "$VERSION" | cut -d. -f1,2)

mkdir -p "$DIR"
{ echo "# Classpath, taken unchanged from Siemens' own launcher (LOGOComfort.app, V$VERSION)"; list ClassPath | grep -v '^\$JAVAROOT' | awk '!s[$0]++'; } > "$DIR/classpath.txt"
{ echo "# Java options, taken from Siemens' own launcher (LOGOComfort.app, V$VERSION). One option per line."; list VMOptions | sed -E 's/^(--[a-z-]+) /\1=/'; } > "$DIR/jvm-options.txt"
unzip -p "$ZIP" '*Picture/MacIcon.icns' > "$DIR/launcher.icns"
sum() { shasum -a 256 "$IN/$1" | cut -d' ' -f1; }
cat > "$DIR/patch.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>id</key>
	<string>$ID</string>
	<key>revision</key>
	<string>1</string>
	<key>displayName</key>
	<string>LOGO!Soft Comfort V$SHORT</string>
	<key>arch</key>
	<string>$ARCH</string>
	<key>mainClass</key>
	<string>$MAIN</string>
	<key>problem</key>
	<string>DRAFT: describe what is broken in this version and what the patch does.</string>
	<!-- All files must match exactly. classes.jar identifies the version, java the chip type. -->
	<key>fingerprints</key>
	<array>
		<dict>
			<key>path</key>
			<string>lib/classes.jar</string>
			<key>sha256</key>
			<string>$(sum lib/classes.jar)</string>
		</dict>
		<dict>
			<key>path</key>
			<string>$JAVA</string>
			<key>sha256</key>
			<string>$(sum "$JAVA")</string>
		</dict>
	</array>
	<key>defaultFolders</key>
	<array>
		<string>~/Applications/LOGOComfort_V$SHORT</string>
		<string>/Applications/LOGOComfort_V$SHORT</string>
	</array>
</dict>
</plist>
PLIST
plutil -lint -s "$DIR/patch.plist"
echo "Drafted $DIR ($(grep -vc '^#' "$DIR/classpath.txt") libraries, $(grep -vc '^#' "$DIR/jvm-options.txt") Java options)"
grep -v '^#' "$DIR/classpath.txt" | while IFS= read -r f; do [ -e "$IN/$f" ] || echo "note: Siemens lists $f, but it is not in the installation"; done
if [ -d "$IN/LOGOComfort.app" ]; then
  if codesign --verify --strict "$IN/LOGOComfort.app" 2>/dev/null; then
    echo "IMPORTANT: the launcher in this installation is validly signed. Try it first, you may not need a patch."
  else echo "The launcher in this installation is not validly signed, so a patch is likely needed."; fi
fi
