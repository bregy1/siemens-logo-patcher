#!/bin/bash
# LOGO Patcher engine. Everything that differs between versions is in patches/<id>/.
# It only assumes Siemens' folder layout: lib/classes.jar and jre/Contents/Home.
#
#   patcher.sh list              supported versions: id, name, default folders
#   patcher.sh find              first default folder with an installation (for the window)
#   patcher.sh find-all          every default folder with an installation; run as root, it
#                                covers the folders of all users (for the command line patcher)
#   patcher.sh status <folder>   what is in this folder?
#   patcher.sh apply  <folder>   install the launcher
#   patcher.sh undo   <folder>   restore the folder to how it was
#
# Output is KEY=value lines, so the app window can show them in any language.
# Exit codes: 0 ok, 10 no LOGO folder, 11 version not supported, 12 wrong chip type,
#   14 program is running, 15 macOS refused the change, 16 check after patching failed,
#   17 files still carry the download flag, 18 not patched,
#   19 this is the Siemens setup folder, not an installation, 2 wrong usage
set -u
# Device management runs scripts with a minimal PATH. Appended, so earlier entries still win.
PATH="$PATH:/usr/bin:/bin:/usr/sbin:/sbin"
HERE="$(cd "$(dirname "$0")" && pwd -P)"
PATCHES="${LOGO_PATCHES:-$HERE/patches}"
APP="LOGOComfort.app"
STATE=".logo-patcher"

say()  { printf '%s=%s\n' "$1" "$2"; }
die()  { say RESULT "$2"; [ -n "${3:-}" ] && say DETAIL "$3"; exit "$1"; }
get()  { plutil -extract "$2" raw -o - "$1/patch.plist" 2>/dev/null; }
hash() { shasum -a 256 "$1" 2>/dev/null | cut -d' ' -f1; }
expand() { case "$1" in '~/'*) printf '%s' "$HOME/${1#\~/}" ;; *) printf '%s' "$1" ;; esac; }
# Like expand, but as root "~/" stands for every user's home folder.
# LOGO_USERS_DIR is only for the tests: it switches this on without root.
expand_all() {
  local h
  case "$1" in
    '~/'*)
      if [ "$(id -u)" = 0 ] || [ -n "${LOGO_USERS_DIR:-}" ]; then
        for h in "${LOGO_USERS_DIR:-/Users}"/*/; do
          h="${h%/}"; [ "${h##*/}" = Shared ] || printf '%s\n' "$h/${1#\~/}"
        done
      else printf '%s\n' "$HOME/${1#\~/}"; fi ;;
    *) printf '%s\n' "$1" ;;
  esac
}

# How many of this patch's fingerprints match the folder? Prints "matched total".
score() {
  local n i ok=0
  n=$(get "$1" fingerprints) || n=0
  for ((i = 0; i < n; i++)); do
    [ "$(hash "$2/$(get "$1" fingerprints.$i.path)")" = "$(get "$1" fingerprints.$i.sha256)" ] && ok=$((ok + 1))
  done
  echo "$ok $n"
}

# Sets PATCH to the folder of the matching patch, or exits with the reason.
detect() {
  local p ok n partial=""
  PATCH=""
  [ -d "$1/CDROM_Installers" ] && die 19 SETUP_FOLDER "$1"
  [ -f "$1/lib/classes.jar" ] || die 10 NOT_A_LOGO_FOLDER "$1"
  for p in "$PATCHES"/*/; do
    p="${p%/}"; read -r ok n <<< "$(score "$p" "$1")"
    if [ "$n" -gt 0 ] && [ "$ok" -eq "$n" ]; then PATCH="$p"; return; fi
    [ "$ok" -gt 0 ] && partial=$(get "$p" id)
  done
  local v; v=$(sed -n 's/^PRODUCT_VERSION_NUMBER=//p' "$1/UninstallerData/installvariables.properties" 2>/dev/null | tr -d '\r' | head -1)
  say FOUND_VERSION "${v:-unknown}"
  [ -n "$partial" ] && say SIMILAR_TO "$partial"
  die 11 UNSUPPORTED_VERSION "classes.jar $(hash "$1/lib/classes.jar")"
}

state_get() { sed -n "s/^$2=//p" "$1/$STATE/state" 2>/dev/null | head -1; }
patched() { [ -f "$1/$STATE/state" ] && [ -d "$1/$APP" ]; }
# True if any process uses this folder's Java, however it was started.
running() { [ -n "$(lsof -t -- "$1/jre/Contents/Home/lib/server/libjvm.dylib" 2>/dev/null)" ]; }

folder() {   # absolute path without symlinks
  [ -n "${1:-}" ] || { sed -n '5,9s/^# *//p' "$0"; exit 2; }
  F="$(cd "$1" 2>/dev/null && pwd -P)" || die 10 NOT_A_LOGO_FOLDER "$1"
}

cmd_list() {   # id, name, default folders (tab separated)
  local p i n d
  for p in "$PATCHES"/*/; do
    p="${p%/}"; n=$(get "$p" defaultFolders) || n=0; d=""
    for ((i = 0; i < n; i++)); do d="${d:+$d, }$(get "$p" defaultFolders.$i)"; done
    printf '%s\t%s\t%s\n' "$(get "$p" id)" "$(get "$p" displayName)" "$d"
  done
}

cmd_find() {
  local p i n d
  for p in "$PATCHES"/*/; do
    p="${p%/}"; n=$(get "$p" defaultFolders) || n=0
    for ((i = 0; i < n; i++)); do
      d=$(expand "$(get "$p" defaultFolders.$i)")
      [ -f "$d/lib/classes.jar" ] && { echo "$d"; return 0; }
    done
  done
  return 0
}

cmd_find_all() {
  local p i n d
  for p in "$PATCHES"/*/; do
    p="${p%/}"; n=$(get "$p" defaultFolders) || n=0
    for ((i = 0; i < n; i++)); do
      expand_all "$(get "$p" defaultFolders.$i)" | while IFS= read -r d; do
        [ -f "$d/lib/classes.jar" ] && echo "$d"
      done
    done
  done | awk '!s[$0]++'
  return 0
}

cmd_status() {
  folder "${1:-}"; detect "$F"
  say PATCH "$(get "$PATCH" id)"; say REVISION "$(get "$PATCH" revision)"; say NAME "$(get "$PATCH" displayName)"
  if ! patched "$F"; then say RESULT NOT_PATCHED
  elif ! codesign --verify --strict "$F/$APP" 2>/dev/null; then say RESULT NEEDS_REPAIR
  elif [ "$(state_get "$F" REVISION)" != "$(get "$PATCH" revision)" ]; then say RESULT UPDATE_AVAILABLE
  else say RESULT PATCHED; fi
}

cmd_apply() {
  folder "${1:-}"; detect "$F"
  local id rev arch f tmp="$F/.logo-patcher-new" previous=""
  id=$(get "$PATCH" id); rev=$(get "$PATCH" revision); arch=$(get "$PATCH" arch)
  say PATCH "$id"; say NAME "$(get "$PATCH" displayName)"
  if [ "$arch" = arm64 ] && [ "$(sysctl -n hw.optional.arm64 2>/dev/null)" != 1 ]; then die 12 WRONG_CHIP "$arch"; fi
  running "$F" && die 14 PROGRAM_RUNNING
  # Files copied straight from a download would be blocked one by one later on.
  for f in jre/Contents/Home/bin/java bin/librxtxSerial.jnilib lib/javafx/lib/libglass.dylib; do
    xattr -p com.apple.quarantine "$F/$f" >/dev/null 2>&1 && die 17 DOWNLOAD_FLAG "$f"
  done

  # 1. Put the new launcher next to its final place and check it there.
  rm -rf "$tmp"; mkdir "$tmp" 2>/dev/null || die 15 NOT_ALLOWED "$F"
  # A downloaded patcher passes its download flag on to the copy (ditto --noqtn does not prevent it).
  # The user has already approved the patcher itself, so the flag is cleared on our own launcher only.
  if ! ditto "$PATCH/$APP" "$tmp/$APP" || ! xattr -cr "$tmp/$APP" || ! codesign --verify --strict "$tmp/$APP" 2>/dev/null; then
    rm -rf "$tmp"; die 16 CHECK_FAILED "launcher copy"
  fi

  # 2. Keep a launcher that was there before. Our own from an earlier run is simply replaced.
  mkdir -p "$F/$STATE"
  if [ -e "$F/$APP" ]; then
    if patched "$F"; then previous="$tmp/previous.app"; else previous="$F/$STATE/original-$APP"; fi
    if [ -e "$previous" ] || ! mv "$F/$APP" "$previous" 2>/dev/null; then
      rm -rf "$tmp"; rmdir "$F/$STATE" 2>/dev/null; die 15 NOT_ALLOWED "$F/$APP"
    fi
  fi

  # 3. Swap in, then test that the bundled Java runs. Roll back if anything is wrong.
  if ! mv "$tmp/$APP" "$F/$APP" || ! "$F/jre/Contents/Home/bin/java" -version >/dev/null 2>&1; then
    rm -rf "${F:?}/$APP"; [ -n "$previous" ] && mv "$previous" "$F/$APP"
    rm -rf "$tmp"; rmdir "$F/$STATE" 2>/dev/null; die 16 CHECK_FAILED "java"
  fi
  printf 'ID=%s\nREVISION=%s\nDATE=%s\n' "$id" "$rev" "$(date '+%Y-%m-%d %H:%M:%S')" > "$F/$STATE/state"
  rm -rf "$tmp"
  # Run as root (device management): the new files belong to whoever owns the installation.
  if [ "$(id -u)" = 0 ]; then chown -R "$(stat -f '%u:%g' "$F")" "$F/$APP" "$F/$STATE"; fi
  say RESULT PATCHED
}

cmd_undo() {
  folder "${1:-}"
  patched "$F" || die 18 NOT_PATCHED "$F"
  running "$F" && die 14 PROGRAM_RUNNING
  mv "$F/$APP" "$F/$STATE/remove.app" 2>/dev/null || die 15 NOT_ALLOWED "$F/$APP"
  if [ -e "$F/$STATE/original-$APP" ]; then mv "$F/$STATE/original-$APP" "$F/$APP" || die 15 NOT_ALLOWED "$F/$APP"; fi
  rm -rf "${F:?}/$STATE"
  say RESULT UNDONE
}

case "${1:-}" in
  list|find|status|apply|undo) c="$1"; shift; "cmd_$c" "$@" ;;
  find-all) shift; cmd_find_all ;;
  *) sed -n '2,19s/^# \{0,1\}//p' "$0"; exit 2 ;;
esac
