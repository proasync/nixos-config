#!/usr/bin/env python3
"""Rewrite old files in place so the SSD reads them fast again.

Why: the laptop's root SSD (SSK portable, SM2320) reads data that has sat untouched for
weeks many times more slowly than fresh data, and writing the same bytes back restores
the speed (measured 2026-12-07, docs/desktop-freeze.md, "Old data reads slowly").

What it does, per regular file older than --older-than days (by inode change time):
read each data extent and write the very same bytes back to the same place, then put
the access and modification times back. Content, size, owner, mode, links and holes stay
as they are; only the inode change time moves, which is also how the next run knows the
file is fresh.

Safety:
  * A file is only touched while this process holds a write lease on it: the kernel
    grants one only if nobody else has the file open, and makes anyone who opens it
    meanwhile wait until the lease is given back (done at once, mid-file if need be).
    Files in use are skipped and picked up by a later run.
  * Under --immutable DIR (the Nix store: nobody ever writes there) no lease is taken,
    so files that are merely open or mapped for reading are refreshed too.
  * The bytes written are the bytes just read, so stopping at any point (Ctrl+C, power
    loss) leaves every file with its original content.
  * Stays on the filesystem of each DIR; never follows symlinks.

usage: disk-refresh.py [options] DIR [DIR ...]
  --older-than DAYS   refresh files not written for this many days (default 21)
  --dry-run           change nothing; report how much is old
  --duty PERCENT      work only about this share of the time (default 100)
  --max-minutes N     stop after N minutes
  --max-gib N         stop after rewriting N GiB
  --immutable DIR     never-modified tree: refresh without a lease (repeatable)
  --exclude DIR       skip this tree (repeatable)
  --quiet             print only the summary
"""
import argparse, errno, fcntl, os, signal, stat, sys, time

CHUNK = 4 << 20

ap = argparse.ArgumentParser(add_help=False)
ap.add_argument("dirs", nargs="*")
ap.add_argument("--older-than", type=float, default=21)
ap.add_argument("--dry-run", action="store_true")
ap.add_argument("--duty", type=float, default=100)
ap.add_argument("--max-minutes", type=float)
ap.add_argument("--max-gib", type=float)
ap.add_argument("--immutable", action="append", default=[])
ap.add_argument("--exclude", action="append", default=[])
ap.add_argument("--quiet", action="store_true")
ap.add_argument("-h", "--help", action="store_true")
args = ap.parse_args()
if args.help or not args.dirs:
    sys.exit(__doc__)

cutoff = time.time() - args.older_than * 86400
immutable = [os.path.realpath(d) + os.sep for d in args.immutable]
exclude = {os.path.realpath(d) for d in args.exclude}
duty = min(100.0, max(1.0, args.duty)) / 100
started = time.monotonic()
stop = False          # set by SIGTERM/SIGINT: finish the current chunk and leave
lease_break = False   # set by SIGIO: someone wants the file we hold

def on_stop(signum, frame):
    global stop
    stop = True

def on_sigio(signum, frame):
    global lease_break
    lease_break = True

signal.signal(signal.SIGTERM, on_stop)
signal.signal(signal.SIGINT, on_stop)
signal.signal(signal.SIGIO, on_sigio)   # the default action would kill us on a lease break

n = dict(seen=0, old=0, done=0, in_use=0, denied=0, changed=0, interrupted=0, errors=0)
b = dict(old=0, done=0)

def extents(fd, size):
    """yield (offset, length) of the parts of the file that hold data (skips holes)"""
    off = 0
    while off < size:
        try:
            start = os.lseek(fd, off, os.SEEK_DATA)
        except OSError as e:
            if e.errno == errno.ENXIO:      # no more data after off
                return
            raise
        end = os.lseek(fd, start, os.SEEK_HOLE)
        yield start, end - start
        off = end

def refresh(path, st, leased):
    """returns the number of bytes rewritten, or a key of n naming why it was skipped"""
    global lease_break
    flags = os.O_RDWR | os.O_NOFOLLOW | os.O_CLOEXEC
    chmodded = False
    try:
        try:
            fd = os.open(path, flags)
        except PermissionError:
            # my own read-only file (node_modules and caches are full of them): make it
            # writable for the instant of the open; the descriptor stays writable after
            # the mode is put back
            if os.geteuid() == 0 or st.st_uid != os.geteuid() or st.st_mode & 0o200:
                raise
            mode = stat.S_IMODE(st.st_mode)
            os.chmod(path, mode | 0o200, follow_symlinks=False)
            chmodded = True
            try:
                fd = os.open(path, flags)
            finally:
                os.chmod(path, mode, follow_symlinks=False)
    except NotImplementedError:
        return "denied"
    except OSError as e:
        if e.errno in (errno.ETXTBSY, errno.EBUSY):
            return "in_use"
        if e.errno in (errno.EACCES, errno.EPERM, errno.EROFS, errno.ELOOP, errno.ENOTSUP):
            return "denied"
        if e.errno == errno.ENOENT:
            return "changed"
        return "errors"
    try:
        now = os.fstat(fd)
        # the same file as the one looked at, and untouched since (the chmod above moves ctime)
        if (now.st_ino, now.st_dev, now.st_size, now.st_mtime_ns) != (st.st_ino, st.st_dev, st.st_size, st.st_mtime_ns) \
           or (not chmodded and now.st_ctime_ns != st.st_ctime_ns) or not stat.S_ISREG(now.st_mode):
            return "changed"
        if leased:
            lease_break = False
            try:
                fcntl.fcntl(fd, fcntl.F_SETLEASE, fcntl.F_WRLCK)
            except OSError as e:
                return "in_use" if e.errno in (errno.EAGAIN, errno.EACCES) else "errors"
        total = 0
        try:
            for start, length in extents(fd, now.st_size):
                pos = start
                while pos < start + length:
                    if stop:
                        return "interrupted"
                    if leased and (lease_break or fcntl.fcntl(fd, fcntl.F_GETLEASE) != fcntl.F_WRLCK):
                        return "interrupted"
                    data = os.pread(fd, min(CHUNK, start + length - pos), pos)
                    if not data:
                        break
                    written = os.pwrite(fd, data, pos)
                    if written != len(data):
                        raise OSError(errno.EIO, "short write")
                    pos += written
                    total += written
            return total
        finally:
            # even after a partial pass: the content is unchanged, so the old times are still right
            try:
                os.utime(fd, ns=(st.st_atime_ns, st.st_mtime_ns))
            except OSError:
                pass
            if leased:
                try:
                    fcntl.fcntl(fd, fcntl.F_SETLEASE, fcntl.F_UNLCK)
                except OSError:
                    pass
    except OSError:
        return "errors"
    finally:
        os.close(fd)

def over_budget():
    if args.max_minutes and time.monotonic() - started > args.max_minutes * 60:
        return True
    return bool(args.max_gib and b["done"] > args.max_gib * (1 << 30))

last_report = time.monotonic()
for top in args.dirs:
    top = os.path.realpath(os.path.expanduser(top))
    try:
        top_dev = os.lstat(top).st_dev
    except OSError as e:
        print(f"{top}: {e.strerror}", file=sys.stderr)
        continue
    for dirpath, dirnames, filenames in os.walk(top):
        # stay on this filesystem, leave excluded trees alone
        keep = []
        for d in dirnames:
            full = os.path.join(dirpath, d)
            try:
                if full not in exclude and os.lstat(full).st_dev == top_dev:
                    keep.append(d)
            except OSError:
                pass
        dirnames[:] = keep
        leased = not any((dirpath + os.sep).startswith(i) for i in immutable)
        for name in filenames:
            if stop or over_budget():
                break
            path = os.path.join(dirpath, name)
            try:
                st = os.lstat(path)
            except OSError:
                continue
            if not stat.S_ISREG(st.st_mode) or st.st_size == 0:
                continue
            n["seen"] += 1
            if st.st_ctime > cutoff:
                continue
            n["old"] += 1
            b["old"] += st.st_blocks * 512
            if args.dry_run:
                continue
            t = time.monotonic()
            result = refresh(path, st, leased)
            if isinstance(result, int):
                n["done"] += 1
                b["done"] += result
            else:
                n[result] += 1
            if duty < 1:
                time.sleep(min(30.0, (time.monotonic() - t) * (1 - duty) / duty))
            if not args.quiet and time.monotonic() - last_report > 30:
                last_report = time.monotonic()
                print(f"  {(last_report - started) / 60:5.1f} min: {n['done']} files, {b['done'] / (1 << 30):.2f} GiB rewritten, "
                      f"{n['in_use']} in use, at {dirpath[:70]}", flush=True)
        if stop or over_budget():
            break
    if stop or over_budget():
        break

mins = (time.monotonic() - started) / 60
if args.dry_run:
    print(f"dry run: {n['seen']} files looked at, {n['old']} older than {args.older_than:g} days "
          f"({b['old'] / (1 << 30):.1f} GiB) in {mins:.1f} min")
else:
    print(f"{n['done']} files ({b['done'] / (1 << 30):.2f} GiB) rewritten of {n['old']} old ones in {mins:.1f} min; "
          f"skipped: {n['in_use']} in use, {n['denied']} not permitted, {n['changed']} changed meanwhile, "
          f"{n['interrupted']} interrupted, {n['errors']} errors"
          + ("; stopped early (signal)" if stop else "; stopped early (budget)" if over_budget() else ""))
