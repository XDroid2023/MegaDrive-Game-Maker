# MegaPack

Open MegaPack.app on macOS 13 or later. Drop one uncompressed Mega Drive /
Genesis cartridge dump into the window, edit the game name, then choose Build
Installer. Open the resulting .pkg with macOS Installer. It installs
`/Applications/<name> (MegaPack).app`. Use distinct names for different games.
Each app contains its own copy of Genesis Plus GX and the cartridge. No network
connection, additional emulator or BIOS is required for standard cartridges.

Supports standard SEGA-header .md, .bin, .gen and interleaved .smd dumps.
Not for CD, 32X, archives or multi-file games. A valid header does not
guarantee game compatibility. Only use trusted games you have rights to use.
The app signatures are local (ad hoc); installers are unsigned and not
notarized, so macOS may warn or block them, especially after transfer.

Every new game uses Scale2x followed by 1280x720 output. The 960x720 game
picture is centered between black bars to preserve the 4:3 aspect ratio.
To update an older game, rebuild and reinstall using
the same ROM and game name. The battery save location stays the same.

## HD Audio

Leave HD Audio off for original Model 1 YM2612 sound. Turn it on before
building to start the game with Genesis Plus GX's enhanced YM3438 FM
synthesis. This changes FM sound generation, not the sample rate or the ROM.
Audio > HD Audio switches modes during play for the current session. Relaunch
to return to the packaged default. CLI builds accept an optional trailing
`--hd-audio` flag.

## Cheats

In a running game, choose Cheats > Edit Codes (Command-E). Enter up to 100
Mega Drive Game Genie (XXXX-XXXX) or Pro Action Replay (123456:ABCD) codes,
one per line. Save & Enable applies them and remembers them for this ROM.
Use Cheats > Enable Cheats to toggle the whole list. Codes are not bundled;
use codes for your exact game revision. Restart the game for startup patches
or to clear lingering effects. Disabling a code does not undo saved progress.

## Cover art

MegaPack reads the header product ID after deinterleaving the ROM. A local
SHA-1 match takes priority to distinguish cartridges sharing an ID. Only the
matched cover filename is requested from Libretro Thumbnails on GitHub; the
ROM, its hash and your file path are never uploaded. Covers are cached in
`~/Library/Caches/local.megapack.converter/Covers`. If no match is available,
use Choose art or continue with the default icon. Remove clears the preview.

The build embeds Cover.png and a multi-resolution Icon.icns in the game's
Contents/Resources before signing. The installer also gets a Finder icon;
that icon relies on metadata that some file transfers discard. The embedded
game art survives transfers. The source ROM is never changed.

Artwork.json adapts the No-Intro Mega Drive DAT from the Libretro database
(CC BY-SA 4.0, see Artwork-LICENSE.txt) into a lookup table using catalog.py.
The license applies to the database, not the individual cover images. Only
use artwork you have the rights to use. Sources for rebuilding the table:

- `.build/games.dat`: https://github.com/libretro/libretro-database/blob/master/metadat/no-intro/Sega%20-%20Mega%20Drive%20-%20Genesis.dat
- `.build/tree.json`: https://api.github.com/repos/libretro-thumbnails/Sega_-_Mega_Drive_-_Genesis/git/trees/master?recursive=1

## Keyboard

Arrow keys move. Z/X/C are A/B/C. A/S/D are X/Y/Z for games detected as
six-button. Return starts, Shift is Mode, Command-F toggles full screen and
Command-Q quits. Switching away pauses emulation. Battery-backed saves go to
`~/Library/Application Support/local.megapack.g<ROM hash>/battery.srm`.

## Build and test

Run `bash build.sh` from this directory with Xcode installed. The script prints
the new app path. Run `bash test.sh "/absolute/path/to/MegaPack.app"` with
Python 3 to generate original test cartridges, build and expand both packages,
verify signatures and exercise the video callback. No installer is run.

The app also accepts `MegaPack.app/Contents/MacOS/MegaPack --build input.md output.pkg`.
This replaces the specified output file.

## Emulator

Genesis Plus GX is for noncommercial use only. See Genesis-Plus-GX-LICENSE.txt,
also included in the generated apps. Genesis.dylib combines the unmodified
Intel and Apple silicon slices from the Libretro macOS nightly archives dated
2026-12-17, using lipo. Sources: https://github.com/libretro/Genesis-Plus-GX
and https://github.com/libretro/RetroArch (libretro.h).

Archive URL: `https://buildbot.libretro.com/nightly/apple/osx/<arch>/latest/genesis_plus_gx_libretro.dylib.zip`

SHA-256 of the original downloads:

- x86_64: 9d78d336c1ad50371b7a339d1e19d0ac211f2b71a8b6ca5ac72bdf4153e9358e
- arm64: 9b0db92c68f1c6758ddaafd03a645d575cd71f46f09392f2e1a413d5e629d18a
