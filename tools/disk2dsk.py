#!/usr/bin/env python3
"""Converts ImageDisk (.IMD) and Teledisk (.TD0) images to the DSK that the core reads.

Usage: disk2dsk.py <image> [<output.dsk>]       one image
       disk2dsk.py <folder> <output folder>     all the ones of a folder

The DSK has the sectors of 512 bytes one after another, by cylinder, side and number: 655360 bytes for a disk
of the Sage II (80 cylinders, 2 sides, 8 sectors from 1 to 8). The disks of 8, 9 or 10 sectors, of one
or two sides and of 40 or 80 cylinders are good too. What the original does not have, or could not be read, is
filled with E5 and there is a warning."""
import os, struct, sys

SECTORS = {8: 1, 9: 1, 10: 0}  # sectors in a track: number of the first one


# --------------------------------------------------------------- ImageDisk

def read_imd(d):
    i = d.index(b'\x1a') + 1
    tracks = {}
    while i < len(d):
        mode, cyl, head, n, code = d[i:i + 5]
        i += 5
        if n and code > 6:
            raise ValueError('sectors of different sizes')
        ids = d[i:i + n]
        i += n * (1 + (head >> 7 & 1) + (head >> 6 & 1))
        size = 128 << code if n else 0
        track = {}
        for number in ids:
            kind = d[i]
            i += 1
            if kind == 0:
                continue
            if kind & 1:
                track[number] = d[i:i + size]
                i += size
            else:
                track[number] = d[i:i + 1] * size
                i += 1
        if n:
            tracks[cyl, head & 1] = (size, track)
    return tracks


# --------------------------------------------------------------- Teledisk

def lzhuf(src):
    """The compression of the .TD0 that start with 'td': LZSS with an adaptive Huffman code"""
    N, F, THRESHOLD = 4096, 60, 2
    CHARS = 256 - THRESHOLD + F
    T = CHARS * 2 - 1
    ROOT = T - 1
    pos_code, pos_len = [], []
    value = 0
    for bits, count in ((3, 1), (4, 3), (5, 8), (6, 12), (7, 24), (8, 16)):
        for _ in range(count):
            pos_code += [value] * (1 << 8 - bits)
            pos_len += [bits] * (1 << 8 - bits)
            value += 1
    freq = [1] * CHARS + [0] * (T + 1 - CHARS)
    parent = [0] * (T + CHARS)
    son = [i + T for i in range(CHARS)] + [0] * (T - CHARS)
    for i in range(CHARS):
        parent[i + T] = i
    i = 0
    for j in range(CHARS, ROOT + 1):
        freq[j] = freq[i] + freq[i + 1]
        son[j] = i
        parent[i] = parent[i + 1] = j
        i += 2
    freq[T] = 0xffff

    def rebuild():
        j = 0
        for i in range(T):
            if son[i] >= T:
                freq[j] = (freq[i] + 1) // 2
                son[j] = son[i]
                j += 1
        i = 0
        for j in range(CHARS, T):
            f = freq[i] + freq[i + 1]
            k = j - 1
            while f < freq[k]:
                k -= 1
            k += 1
            freq[k + 1:j + 1] = freq[k:j]
            freq[k] = f
            son[k + 1:j + 1] = son[k:j]
            son[k] = i
            i += 2
        for i in range(T):
            k = son[i]
            parent[k] = i
            if k < T:
                parent[k + 1] = i

    def update(c):
        if freq[ROOT] == 0x8000:
            rebuild()
        c = parent[c + T]
        while True:
            freq[c] += 1
            k = freq[c]
            other = c + 1
            if k > freq[other]:
                while k > freq[other + 1]:
                    other += 1
                freq[c], freq[other] = freq[other], k
                i, j = son[c], son[other]
                parent[i] = other
                if i < T:
                    parent[i + 1] = other
                son[other] = i
                parent[j] = c
                if j < T:
                    parent[j + 1] = c
                son[c] = j
                c = other
            c = parent[c]
            if c == 0:
                return

    data = src + bytes(16)
    pos = 0
    end = len(src) * 8
    out = bytearray()
    ring = bytearray(b' ' * N)
    r = N - F
    while pos < end:
        c = son[ROOT]
        while c < T:
            c = son[c + (data[pos >> 3] >> 7 - (pos & 7) & 1)]
            pos += 1
        c -= T
        update(c)
        if pos > end:
            break
        if c < 256:
            out.append(c)
            ring[r] = c
            r = r + 1 & N - 1
            continue
        q = pos >> 3
        i = (data[q] << 16 | data[q + 1] << 8 | data[q + 2]) >> 16 - (pos & 7) & 255
        pos += 8
        high = pos_code[i] << 6
        for _ in range(pos_len[i] - 2):
            i = i << 1 | data[pos >> 3] >> 7 - (pos & 7) & 1
            pos += 1
        m = r - (high | i & 0x3f) - 1 & N - 1
        for k in range(c - 255 + THRESHOLD):
            ch = ring[m + k & N - 1]
            out.append(ch)
            ring[r] = ch
            r = r + 1 & N - 1
    return bytes(out)


def read_td0(d):
    b = lzhuf(d[12:]) if d[:2] == b'td' else d[12:]
    i = 0
    if d[7] & 0x80:
        i = 10 + struct.unpack('<H', b[2:4])[0]
    tracks = {}
    while b[i] != 255:
        n, cyl, head = b[i:i + 3]
        i += 4
        size = 0
        track = {}
        for _ in range(n):
            _, _, number, code, flags, _ = b[i:i + 6]
            i += 6
            if flags & 0x30:
                continue
            count = struct.unpack('<H', b[i:i + 2])[0]
            how = b[i + 2]
            x = b[i + 3:i + 2 + count]
            i += 2 + count
            if how == 0:
                sector = x
            elif how == 1:
                sector = x[2:4] * struct.unpack('<H', x[:2])[0]
            else:
                sector = b''
                k = 0
                while k < len(x):
                    if x[k] == 0:
                        sector += x[k + 2:k + 2 + x[k + 1]]
                        k += 2 + x[k + 1]
                    else:
                        sector += x[k + 2:k + 2 + 2 * x[k]] * x[k + 1]
                        k += 2 + 2 * x[k]
            size = max(size, 128 << code)
            if number not in track:
                track[number] = sector
        if track:
            tracks[cyl, head & 1] = (size, track)
    return tracks


# --------------------------------------------------------------- DSK

def convert(d):
    """image -> DSK, list of warnings"""
    if d[:3] == b'IMD':
        tracks = read_imd(d)
    elif d[:2].lower() == b'td':
        tracks = read_td0(d)
    else:
        raise ValueError('it is not IMD or TD0')
    if not tracks:
        raise ValueError('there is nothing in it')
    sizes = {size for size, _ in tracks.values()}
    if sizes != {512}:
        raise ValueError('its sectors are not of 512 bytes (%s)' % ', '.join(map(str, sorted(sizes))))
    # the most usual number of sectors, and the first one of them
    counts = [len(track) for _, track in tracks.values()]
    count = max(set(counts), key=counts.count)
    if count not in SECTORS:
        raise ValueError('it has %d sectors in a track, and the core knows the disks of 8, 9 and 10' % count)
    sides = 1 + max(h for _, h in tracks)
    cylinders = 40 if max(c for c, _ in tracks) < 43 else 80
    if cylinders == 80 and sides == 1:
        raise ValueError('80 cylinders and one side: the core does not know these disks')
    out, missing, extra = bytearray(), [], 0
    for c in range(cylinders):
        for h in range(sides):
            _, track = tracks.get((c, h), (0, {}))
            first = SECTORS[count]
            if track and min(track) >= first + count:
                first = min(track)  # the second side of some disks goes on with the numbers
            for number in range(first, first + count):
                sector = track.get(number)
                if sector is None or len(sector) != 512:
                    missing.append('%d/%d/%d' % (c, h, number))
                    sector = b'\xe5' * 512
                out += sector
            extra += sum(not first <= number < first + count for number in track)
    notes = []
    if missing:
        notes.append('%d sectors missing: %s%s' % (len(missing), ' '.join(missing[:8]), ' ...' if len(missing) > 8 else ''))
    if extra:
        notes.append('%d sectors with other numbers left out' % extra)
    return bytes(out), notes


def main():
    if len(sys.argv) not in (2, 3) or sys.argv[1] in ('-h', '--help'):
        sys.exit(__doc__)
    source = sys.argv[1]
    if os.path.isdir(source):
        if len(sys.argv) != 3:
            sys.exit(__doc__)
        os.makedirs(sys.argv[2], exist_ok=True)
        jobs = [(os.path.join(source, f), os.path.join(sys.argv[2], os.path.splitext(f)[0] + '.dsk'))
                for f in sorted(os.listdir(source)) if f.lower().endswith(('.imd', '.td0'))]
    else:
        jobs = [(source, sys.argv[2] if len(sys.argv) == 3 else os.path.splitext(source)[0] + '.dsk')]
    failed = 0
    for source, target in jobs:
        try:
            with open(source, 'rb') as f:
                data, notes = convert(f.read())
        except (ValueError, IndexError, struct.error) as e:
            print('%s: not converted, %s' % (os.path.basename(source), e))
            failed += 1
            continue
        if os.path.exists(target) and os.path.samefile(source, target):
            sys.exit('the output is the same file: ' + target)
        with open(target, 'wb') as f:
            f.write(data)
        print('%s: %d bytes%s' % (os.path.basename(target), len(data), ''.join('. ' + n for n in notes)))
    sys.exit(1 if failed else 0)


if __name__ == '__main__':
    main()
