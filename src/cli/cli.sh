#!/bin/sh
# LOGO Patcher cli @VERSION@
# Patches LOGO!Soft Comfort without a window, for example from device management (MDM).
# Contains everything it needs, so this one file is enough.
#
# Usage:
#   "LOGO Patcher cli"                       patch every installation in the default folders
#   "LOGO Patcher cli" apply  [--folder F]   the same, or only folder F
#   "LOGO Patcher cli" status [--folder F]   show the state; exit 0 only if all are patched
#   "LOGO Patcher cli" undo   [--folder F]   remove the patch
#   "LOGO Patcher cli" list                  supported versions and their default folders
#   "LOGO Patcher cli" --help | --version
#
# Run as root (as device management does), the default folders of every user are covered,
# and the new files belong to the user who owns the installation.
# Installations that are already patched are skipped, so it is safe to run it repeatedly.
#
# Exit codes: 0 ok, 2 wrong usage, 3 this file is damaged, 10 no installation found,
#   11 version not supported, 12 wrong chip type, 14 program is open, 15 macOS refused the change,
#   16 check after patching failed, 17 files carry the download flag,
#   19 Siemens setup folder instead of an installation, 20 status: not everything is patched
VERSION="@VERSION@"
PAYLOAD_SHA256="@PAYLOAD_SHA256@"
PATH="$PATH:/usr/bin:/bin:/usr/sbin:/sbin"

usage() { cat <<'__LOGO_USAGE__'
@USAGE@
__LOGO_USAGE__
}

# Engine and patches, packed by build.sh. Kept in the script itself (not read from the file),
# so it also works when device management passes the script in through standard input.
payload() { cat <<'__LOGO_PAYLOAD__'
@PAYLOAD@
__LOGO_PAYLOAD__
}

val() { printf '%s\n' "$1" | sed -n "s/^$2=//p" | head -1; }

explain() {   # $1 = RESULT from the engine, $2 = DETAIL
  case "$1" in
    PATCHED)             echo "patched" ;;
    NOT_PATCHED)         echo "not patched" ;;
    NEEDS_REPAIR)        echo "launcher damaged, run apply to repair" ;;
    UPDATE_AVAILABLE)    echo "a newer patch is available, run apply" ;;
    UNDONE)              echo "patch removed, folder is back to how it was" ;;
    NOT_A_LOGO_FOLDER)   echo "no LOGO!Soft Comfort installation in this folder" ;;
    SETUP_FOLDER)        echo "this is the Siemens setup folder, not an installation" ;;
    UNSUPPORTED_VERSION) echo "no patch for this version yet, nothing was changed" ;;
    WRONG_CHIP)          echo "this patch is for $2 Macs" ;;
    PROGRAM_RUNNING)     echo "LOGO!Soft Comfort is open, quit it and run again" ;;
    NOT_ALLOWED)         echo "macOS did not allow the change to $2" ;;
    DOWNLOAD_FLAG)       echo "files were copied straight from a download, install with the Siemens setup" ;;
    CHECK_FAILED)        echo "check after patching failed ($2), everything was set back" ;;
    *)                   echo "unexpected: $1 $2" ;;
  esac
}

cmd=apply; folder=""
while [ $# -gt 0 ]; do
  case "$1" in
    apply|status|undo|list) cmd="$1" ;;
    --folder) [ $# -ge 2 ] || { echo "--folder needs a folder"; exit 2; }; shift; folder="$1" ;;
    --folder=*) folder="${1#--folder=}" ;;
    -h|--help) usage; exit 0 ;;
    --version) echo "LOGO Patcher cli $VERSION"; exit 0 ;;
    *) echo "Unknown argument: $1"; echo; usage; exit 2 ;;
  esac
  shift
done

T=$(mktemp -d "${TMPDIR:-/tmp}/logo-patcher.XXXXXX") || exit 3
trap 'rm -rf "$T"' EXIT
trap 'exit 1' INT TERM HUP
payload | tr -d '\r' > "$T/payload.b64"
if [ "$(shasum -a 256 "$T/payload.b64" | cut -d' ' -f1)" != "$PAYLOAD_SHA256" ] \
   || ! base64 -d -i "$T/payload.b64" | tar -xzf - --no-same-owner -C "$T" 2>/dev/null; then
  echo "This file is damaged (it was changed after it was built). Nothing was changed."; exit 3
fi
ENGINE="$T/patcher.sh"; export LOGO_PATCHES="$T/patches"

echo "LOGO Patcher cli $VERSION: $cmd, $(date '+%Y-%m-%d %H:%M:%S'), running as $(id -un)"
if [ "$cmd" = list ]; then /bin/bash "$ENGINE" list; exit 0; fi

if [ -n "$folder" ]; then targets="$folder"; else targets=$(/bin/bash "$ENGINE" find-all); fi
if [ -z "$targets" ]; then
  echo "No LOGO!Soft Comfort installation found in the default folders. Nothing was changed."
  echo "Run with 'list' to see them, or use --folder."
  exit 10
fi

overall=0
fail() { [ "$overall" -eq 0 ] && overall="$1"; }
report() { printf '  %-16s %s\n' "$1" "$2"; [ -n "${3:-}" ] && printf '  %-16s %s\n' "" "$3"; }

while IFS= read -r f; do
  out=$(/bin/bash "$ENGINE" status "$f" </dev/null 2>&1); rc=$?; res=$(val "$out" RESULT)
  if [ $rc -ne 0 ]; then report FAILED "$f" "$(explain "$res" "$(val "$out" DETAIL)")"; fail $rc; continue; fi
  case "$cmd" in
    status)
      if [ "$res" = PATCHED ]; then report OK "$f" "$(val "$out" NAME), patch $(val "$out" PATCH) revision $(val "$out" REVISION)"
      else report "NOT PATCHED" "$f" "$(explain "$res")"; fail 20; fi ;;
    apply)
      if [ "$res" = PATCHED ]; then report "ALREADY DONE" "$f" "$(val "$out" NAME)"; continue; fi
      out=$(/bin/bash "$ENGINE" apply "$f" </dev/null 2>&1); rc=$?; res=$(val "$out" RESULT)
      if [ $rc -eq 0 ]; then report PATCHED "$f" "$(val "$out" NAME), patch $(val "$out" PATCH)"
      else report FAILED "$f" "$(explain "$res" "$(val "$out" DETAIL)")"; fail $rc; fi ;;
    undo)
      if [ "$res" = NOT_PATCHED ]; then report "NOTHING TO DO" "$f" "not patched"; continue; fi
      out=$(/bin/bash "$ENGINE" undo "$f" </dev/null 2>&1); rc=$?; res=$(val "$out" RESULT)
      if [ $rc -eq 0 ]; then report UNDONE "$f"
      else report FAILED "$f" "$(explain "$res" "$(val "$out" DETAIL)")"; fail $rc; fi ;;
  esac
done <<__LOGO_TARGETS__
$targets
__LOGO_TARGETS__

exit "$overall"
