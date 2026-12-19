"""Normalize the small, freshly generated HFS+ catalog used by build.sh.

The folder-to-DMG path copies the builder's macOS provenance attributes.
makehybrid omits them, but it sets the Finder icon position to (-1, -1),
which makes strict code signing reject the installed app. Reset those fields
and the build machine's numeric owner IDs before compression. Never modify
the original image or any file data. Layouts follow the Mac SDK hfs_format.h.
"""

from pathlib import Path
from struct import unpack_from


def require(condition):
    if not condition:
        raise SystemExit("Unexpected HFS+ layout. Refusing to package the image.")


disk = bytearray(Path("volume.dmg").read_bytes())


def u16(offset):
    return unpack_from(">H", disk, offset)[0]


def u32(offset):
    return unpack_from(">I", disk, offset)[0]


# The second 512-byte partition map entry identifies the HFS+ volume.
entry = 2 * 512
require(disk[entry:entry+2] == b"PM" and disk[entry+48:entry+58] == b"Apple_HFS\0")
base = 512 * u32(entry + 8)
limit = base + 512 * u32(entry + 12)
header = base + 1024
require(limit <= len(disk) and disk[header:header+4] == b"H+\0\4")
block = u32(header + 40)
require(base + block * u32(header + 44) == limit)
require(u32(header + 352 + 12) == 0)  # no extended attributes fork
fork = header + 272
catalog = base + block * u32(fork + 16)
length = block * u32(fork + 20)
require(header + 512 <= catalog and catalog + length <= limit)
require(u32(fork + 12) * block == length)  # one contiguous extent only
require(disk[catalog + 8] == 1)  # B-tree header node
tree = catalog + 14
size = u16(tree + 18)
nodes = u32(tree + 22)
require(size >= 4096 and size * nodes <= length)

expected = {p.name for p in Path("payload").rglob("*")} | {"Skater XL Mac Tools"}
seen = []
for index in range(1, nodes):
    node = catalog + index * size
    if disk[node + 8] != 255:  # only leaf nodes contain file/folder records
        continue
    count = u16(node + 10)
    require(count < size // 4)
    offsets = [u16(node + size - 2 * (i + 1)) for i in range(count + 1)]
    for start, end in zip(offsets, offsets[1:]):
        require(14 <= start < end <= size - 2 * (count + 1))
        key = node + start
        record = key + 2 + u16(key)
        require(key + 8 <= record < node + end)
        kind = u16(record)
        if kind not in (1, 2):  # folder or file
            continue
        require(node + end - record == (88 if kind == 1 else 248))
        name = disk[key+8:record].decode("utf-16be")
        require(name in expected)
        seen.append(name)
        finder = record + 48
        require(disk[finder+10:finder+14] in (bytes(4), b"\xff" * 4))
        disk[finder+10:finder+14] = bytes(4)
        disk[record+32:record+40] = bytes(8)  # HFSPlusBSDInfo owner and group

require(sorted(seen) == sorted(expected))
with Path("normalized.dmg").open("xb") as out:
    out.write(disk)
