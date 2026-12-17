# LOGO Patcher

Makes Siemens LOGO!Soft Comfort start on current Macs. One patcher, one patch per version.

> Not affiliated with or endorsed by Siemens. LOGO! and LOGO!Soft Comfort are trademarks of Siemens AG.
> This repository contains no Siemens software: you need your own licensed installation.

## What is broken

Siemens' setup installs everything correctly, except that its launcher `LOGOComfort.app` has an
incomplete code signature. macOS reports: *code has no resources but signature indicates they must
be present*. The program behind it is fine.

The patch adds a new, sealed `LOGOComfort.app`. It starts the unchanged Siemens program with the
Java version and settings that Siemens ships. Nothing else in the folder is changed, and the patch
can be undone.

## Download

Ready-to-use binaries are in [`dist/`](dist):

| File | What it is |
|---|---|
| `LOGO-Patcher-<version>.zip` | The patcher app with a window. Download, double-click to unpack, open. |
| `LOGO Patcher cli` | The command line version, one file, for device management (see below). |
| `LOGO Patcher.app` | The same app, unpacked, for those who clone the repository. |

Both are self-contained: they need nothing but macOS itself. No Apple developer tools, no Java
(the patched program uses the Java that the Siemens setup installs), no internet connection.
They are not notarized by Apple, so macOS asks once (see below). The launcher uses the default icon
because Siemens' icon is not part of this repository.

## Using it

1. Install LOGO!Soft Comfort with the Siemens setup
   (`CDROM_Installers/Disk1/InstData/Mac_aarch64/VM/Setup.app`).
2. Open `LOGO Patcher.app`. It finds the default folder `~/Applications/LOGOComfort_V9.0` by itself.
   With *Other Folder* choose the **installed** folder (it contains `lib` and `jre`), not the setup folder
   (it contains `CDROM_Installers`).
3. Click *Install Patch*, then *Open Program*.

On other Macs, pass on `dist/LOGO-Patcher-<version>.zip`, or use the command line version below. macOS blocks the first start there:
click *Done* (not *Move to Trash*), then System Settings > Privacy & Security > *Open Anyway*.

Run the Siemens setup again? Then run the patcher again as well.

## Command line version (device management)

`dist/LOGO Patcher cli` does the same without a window. It is one self-contained file, so it can be
uploaded or pasted into device management (MDM) as a script.

Without arguments it patches every installation in the default folders. Run as root, as device
management does, that includes the `~/Applications` folder of every user. The new files then
belong to the user who owns the installation. Installations that are already patched are skipped,
so it can run repeatedly.

```bash
"LOGO Patcher cli"                          # patch the default folders
"LOGO Patcher cli" status                   # exit 0 only if everything is patched
"LOGO Patcher cli" apply --folder "/path"   # one specific installation
"LOGO Patcher cli" undo                     # remove the patch again
"LOGO Patcher cli" list                     # supported versions and default folders
```

Exit codes: 0 ok, 3 the file was changed after the build, 10 no installation found,
11 version not supported, 14 LOGO!Soft Comfort is open, 20 (status) not everything patched.
`--help` lists them all. Every run prints one line per installation for the device management log.

## Supported versions

| Patch | Tested with |
|---|---|
| `9.0.0.0-mac-arm64` | Apple M3, macOS 26.6.2, 13 Dec 2026. Start, window and opening an `.lsc` file. **Not tested:** transfer to a LOGO! device. |
| | Command line version: tested as a normal user, and with several users simulated. **Not yet tested:** a real run as root through device management. |

Other versions are refused without changing anything.

## When Siemens releases a new version

1. **Install** it with the Siemens setup and try its own launcher. If it opens, no patch is needed.
2. **Back up:** `cp -Rpc ~/Applications/LOGOComfort_V9.1 backup/<date>_V9.1`
3. **Draft the patch:** `tools/new-patch.sh ~/Applications/LOGOComfort_V9.1 "<Siemens media folder>"`
   It reads version, chip type, libraries and Java options from the new release.
4. **Review** the new folder in `patches/`, and replace the text under `problem`.
5. **Build:** `./build.sh`. All patches end up in both the app and the command line version. Commit `dist/` as well, so the repository always holds the current binaries. Raise `VERSION` in `build.sh`.
6. **Test automatically:** `tests/run-tests.sh backup/<date>_V9.1 "<Siemens media folder>"`,
   and again with the backup of every older version.
7. **Test by hand:** patch, open the program, open an `.lsc` file, run a simulation,
   transfer to a device, undo.
8. **Add a line** to the table above and pass on the new zip.

Changing an existing patch: raise `revision` in its `patch.plist`. The patcher then offers the update.

## Folders

| Path | Content |
|---|---|
| `patches/<version>-mac-<chip>/` | Everything specific to one version: fingerprints, libraries, Java options. The Siemens icon stays local (see below) |
| `src/patcher/` | The patcher: `patcher.sh` does the work, `main.applescript` is the window |
| `src/cli/` | The command line version. `build.sh` packs the engine and all patches into it |
| `src/launcher/` | The launcher that gets installed, shared by all versions |
| `tools/new-patch.sh` | Drafts a patch for a new version |
| `tests/run-tests.sh` | Tests on throwaway copies |
| `dist/` | Ready-to-use binaries, built by `build.sh` from the repository alone. Committed |
| `build/`, `dist-local/` | Generated by `build.sh`, not committed. `dist-local/` comes from `./build.sh --with-siemens-icon` |
| `backup/` | Copies of installations from before patching (kept local, never committed) |

## Good to know

- No Apple developer tools needed. `build.sh` refuses commands that would open that install prompt.
- If the program does not start: `~/Library/Logs/LOGOComfort/launcher.log` holds the last start.
  The line about `com.sun.java.swing.plaf.windows` is harmless.
- Double-clicking an `.lsc` file does not open it. Use *File > Open* in the program.
- Siemens' icon is not in the repository. `tools/new-patch.sh` copies it from the Siemens media into the
  patch folder; without it, the launcher gets the default icon.
  `./build.sh --with-siemens-icon` builds a version with it into `dist-local/` for your own use.
  `dist/` never contains it: `build.sh` stops if it finds the icon there.
- The icon and program belong to Siemens. Only use the patcher with licensed installations.
