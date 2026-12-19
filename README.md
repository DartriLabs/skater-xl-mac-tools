# Skater XL Mac Tools

A free, unofficial installer, launcher and controller tester for **Apple silicon Macs running macOS 13 or later**.

**The game is not included.** To play, you need your own compatible native Skater XL `.app` and a Steam account that owns the game. This tool cannot build or download a Mac port from a Windows Steam installation. If you only have the Windows game, you can still use the controller tester.

## Get started

1. Download the DMG and matching `.sha256` file from **Releases**. To check the download, run `shasum -a 256 -c Skater-XL-Mac-Tools-0.1.0.dmg.sha256` in the folder containing both files.
2. Open the DMG, drag **Skater XL Mac Tools** to **Applications**, then eject the disk image.
3. Open the app and choose **Controller** to check a gamepad, or **Setup** to select your game.

The DMG is about **1.32 MB**. The tools occupy **1.73 MB** unpacked. This release is ad-hoc signed and has no Apple notarization. macOS may block it. You can review the source and build it locally using the steps below.

## Set up the game

Drop your trusted native `.app` onto **Setup**, or click **Choose App**. The tool checks the app structure, native executables, Steam configuration, Mac content and code signature. A signature integrity check alone cannot establish who created a build.

- **Use in Place** remembers the selected location and avoids copying the game.
- **Install a Copy** stages and checks a separate copy at `~/Applications/Skater XL Native.app`. An existing copy is left intact. Allow space for the full game. The tested build measured **8.21 GB** with 820 Mac content bundles.
- **Play with Steam** starts Steam for Mac if needed. Sign in through Steam and leave it running while you play. If automatic detection times out, confirm that Steam is ready before continuing.
- **Forget** clears the saved path and leaves game files and saves on disk. To use that game again, select it in Setup.

The installer was tested with a self-contained ARM64 build of version 1.2.10.4. It expects a signed, thin ARM64 executable and Unity player, Mac content bundles and a Steam integration. Windows folders, shortcuts, wrappers and apps with internal symlinks are unsupported.

## Check a controller

Pair a controller in macOS or connect it by USB. The **Controller** tab shows the first extended gamepad reported by macOS, with Xbox labels for both sticks, stick clicks, triggers, bumpers, face buttons and the D-pad. It works independently of Steam and the game. It displays inputs without recording them or changing your mappings.

The [standalone Xbox controller bridge and tests](Controller/README.md) are available as source for developers. The installer does not inject this library into the game.

## Local data

Mac Tools stores the chosen app location in local preferences. When you press Play, it checks the end of Steam’s local connection log for a successful login during the current session. The tool has no telemetry, uploads no logs and asks for no API keys or Steam credentials. Steam and the game handle their own network connections and license checks.

## Build and test

On an Apple silicon Mac with Xcode or the Command Line Tools, run these commands from the repository root. Choose a fresh output folder outside the checkout.

```sh
Scripts/build.sh ../mac-tools-release
make -C Controller check
xcrun swiftc -parse-as-library Sources/GameCopy.swift Tests/InstallCheck.swift -o ../mac-tools-release/install-check
../mac-tools-release/install-check
```

The build script compiles the app, draws the icon, applies an ad-hoc signature, packages the DMG, checks the mounted app against the original and writes a SHA-256 checksum. Use `Scripts/build.sh --app-only ../mac-tools-local` to skip disk image creation.

The installer test rejects an unrelated app. To exercise a full copy, pass the path of your own native game as its sole argument. It creates and removes a temporary copy, checks overwrite protection and tests a missing file without launching the game.

This independent project has no affiliation with Easy Day Studios or Valve. No game files, recovered game code, Steam binaries or Unity project are distributed here.
