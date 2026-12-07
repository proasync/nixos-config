#!/usr/bin/env python3
"""Does the disk read old files more slowly than new ones?

Samples files (16 KiB - 2 MiB) under the given directories, groups them by the month
they were written (inode change time) and reads each one with O_DIRECT, so every read
comes from the disk and not from the page cache. Read-only, no root needed; use
directories you own. Background: docs/desktop-freeze.md, "Old data reads slowly".

usage: disk-read-age.py [-n FILES_PER_MONTH] DIR [DIR ...]
"""
import collections, datetime, mmap, os, random, sys, time

args = sys.argv[1:]
per_month = 300
if args[:1] == ["-n"]:
    per_month, args = int(args[1]), args[2:]
if not args:
    sys.exit(__doc__)

buf = mmap.mmap(-1, 1 << 20)          # page-aligned, as O_DIRECT needs
files = []
for root in args:
    found = 0
    for dirpath, _, names in os.walk(os.path.expanduser(root)):
        for name in names:
            path = os.path.join(dirpath, name)
            try:
                st = os.lstat(path)
            except OSError:
                continue
            if (st.st_mode & 0o170000) == 0o100000 and 16 << 10 <= st.st_size <= 2 << 20:
                files.append((path, st.st_ctime))
                found += 1
        if found >= 40000:
            break
random.seed(5)
random.shuffle(files)
months = collections.defaultdict(list)
for path, ctime in files:
    key = datetime.datetime.fromtimestamp(ctime).strftime("%Y-%m")
    if len(months[key]) < per_month:
        months[key].append(path)

print("written  | files   MiB | ms per file: median    p90    p99    max | MB/s")
for key in sorted(months):
    times, nbytes, start = [], 0, time.monotonic()
    for path in months[key]:
        try:
            fd = os.open(path, os.O_RDONLY | os.O_DIRECT)
        except OSError:
            continue
        t = time.monotonic()
        try:
            while True:
                n = os.readv(fd, [buf])
                if n <= 0:
                    break
                nbytes += n
        except OSError:
            pass
        os.close(fd)
        times.append((time.monotonic() - t) * 1000)
    if len(times) < 30:
        continue
    wall = time.monotonic() - start
    times.sort()
    q = lambda f: times[min(len(times) - 1, int(len(times) * f))]
    print(f"{key}  | {len(times):5d} {nbytes >> 20:5d} | {q(.5):19.2f} {q(.9):6.2f} {q(.99):6.1f} {times[-1]:6.1f} | "
          f"{nbytes / wall / 1e6:5.0f}", flush=True)
