#!/bin/bash
set -eu
converter="$1/Contents/MacOS/MegaPack"
testdir=$(mktemp -d)
python3 - "$testdir" <<'PY'
import pathlib, struct, sys
folder = pathlib.Path(sys.argv[1])
rom = bytearray(65536)
struct.pack_into(">II",rom,0,0xffff00,0x200)
rom[256:272] = b"SEGA GENESIS    "
rom[496:499] = b"JUE"
struct.pack_into(">IIII",rom,0x1a0,0,len(rom)-1,0xff0000,0xffffff)
# Set VDP background to red, then spin.
code = bytes.fromhex("46fc 2700 33fc 8144 00c00004 23fc c0000000 00c00004 33fc 000e 00c00000 60fe")
rom[512:512+len(code)] = code
(folder/"Red.md").write_bytes(rom)
smd = bytearray(512)
for i in range(0,len(rom),16384):
    block = rom[i:i+16384]
    smd.extend(block[1::2]+block[::2])
(folder/"Red.smd").write_bytes(smd)
(folder/"Invalid.bin").write_bytes(bytes(16384))
PY
if "$converter" --build "$testdir/Invalid.bin" "$testdir/invalid.pkg"; then exit 1; fi
for ext in md smd; do
    option=""
    expected=false
    if [ "$ext" = smd ]; then option=--hd-audio; expected=true; fi
    "$converter" --build "$testdir/Red.$ext" "$testdir/$ext.pkg" $option
    pkgutil --expand-full "$testdir/$ext.pkg" "$testdir/$ext"
    app="$testdir/$ext/Payload/Red (MegaPack).app"
    test "$(plutil -extract MegaPackHDAudio raw "$app/Contents/Info.plist")" = "$expected"
    cmp "$testdir/Red.md" "$app/Contents/Resources/cartridge.md"
    codesign --verify --deep --strict "$app"
    "$app/Contents/MacOS/Player" --test
done
echo "Test packages: $testdir"
