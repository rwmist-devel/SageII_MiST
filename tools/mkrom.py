#!/usr/bin/env python3
"""Makes SAGE2.ROM, the file of the ROM that the core reads from the SD card.

Usage: mkrom.py [<what> [<what>]] [-o SAGE2.ROM]
  nothing                   it downloads the ROM 1.2 of the Sage II from the repository of the simulator SIMH
  sage2.zip                 the one of MAME
  sage2.u17 sage2.u18       its two files (even bytes, odd bytes)
  sage-ii.hex               S records, as the ones of the SAGE simulator of SIMH (SAGE/FILES)
  file.bin                  8 or 16 KB, already in order"""
import sys, urllib.request, zipfile, zlib
# always the same version of the file, that is checked
URL = 'https://raw.githubusercontent.com/open-simh/simh/87eb7d5e96f9ce0ee6ac183e20160e5c486b0712/SAGE/FILES/sage-ii.hex'
CRC = 0xD1C29A41
a = sys.argv[1:]
out = 'SAGE2.ROM'
if '-o' in a:
    i = a.index('-o'); out = a[i + 1]; del a[i:i + 2]
if a and a[0] in ('-h', '--help'):
    sys.exit(__doc__)
def s_records(text):
    m = {}
    for l in text.split():
        if l[:2] in ('S1', 'S2', 'S3'):
            n = int(l[1]) + 1; b = bytes.fromhex(l[2:])
            if sum(b) & 255 != 255: sys.exit('bad checksum: ' + l)
            at = int.from_bytes(b[1:1 + n], 'big')
            for i, x in enumerate(b[1 + n:-1]): m[at + i & 0x3fff] = x
    size = 0x4000 if m and max(m) >= 0x2000 else 0x2000
    return bytes(m.get(i, 255) for i in range(size))
def weave(even, odd): return bytes(x for p in zip(even, odd) for x in p)
if not a:
    print('Downloading', URL)
    try:
        d = urllib.request.urlopen(URL, timeout=30).read()
    except OSError as e:
        sys.exit(f'It cannot be downloaded ({e}). Get the file with the browser and use: mkrom.py sage-ii.hex')
    rom = s_records(d.decode('latin1'))
    if zlib.crc32(rom) != CRC: sys.exit('the file that has come is not the ROM 1.2')
elif zipfile.is_zipfile(a[0]):
    z = zipfile.ZipFile(a[0]); n = {i.split('/')[-1].lower(): i for i in z.namelist()}
    rom = weave(z.read(n['sage2.u17']), z.read(n['sage2.u18']))
elif len(a) == 2:
    d = [open(f, 'rb').read() for f in a]
    rom = weave(*d)
else:
    d = open(a[0], 'rb').read()
    rom = s_records(d.decode('latin1')) if d[:1] == b'S' else d
if len(rom) not in (0x2000, 0x4000): sys.exit(f'{len(rom)} bytes: it has to be 8192 or 16384')
pc = int.from_bytes(rom[4:8], 'big') & 0x3fff
if rom[pc:pc + 2] != b'\x4e\x70': sys.exit('it does not start as a ROM of the Sage: perhaps the two files are in the other order')
open(out, 'wb').write(rom)
c = zlib.crc32(rom)
print(f'{out}: {len(rom)} bytes, CRC {c:08X}')
