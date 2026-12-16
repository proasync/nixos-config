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
  * Each file is first read once through a read-only descriptor. That is the slow part
    (old data) and keeps nobody out; afterwards the data sits in the page cache, so the
    part below runs at memory speed, a few milliseconds per file.
  * A file is only written while this process holds a write lease on it: the kernel
    grants one only if nobody else has the file open, and makes anyone who opens or
    starts (executes) it meanwhile wait until the lease is given back, which takes a
    millisecond or so per MiB. Files in use are skipped and picked up by a later run.
    The lease is given back by closing the file, never by unlocking first (a starter
    that was waiting would go ahead while the file is still open for writing).
  * Known gap: starting a file as a program fails with "Text file busy" while anyone
    has it open for writing, and for some ten microseconds, between opening the file
    and getting the lease, nothing makes the starter wait. In tests that rewrote one
    program non-stop while starting it 400 times a second, 0.03-0.08 % of the starts
    failed. A real pass opens each file once.
  * Under --immutable DIR (the Nix store: nobody ever writes there) a file that is in
    use, so that no lease can be had, is refreshed all the same if it cannot be started
    as a program: a data file (no execute bit) or a shared library (.so in its name).
    The libraries every running program has mapped are the ones a boot reads first.
    Such a file is opened for writing one 1 MiB piece at a time. Programs and scripts
    that are in use are left alone, and so are the dynamic loaders (ld-linux*, which
    the kernel opens like a program at every program start): starting a file fails
    without a lease nothing would make a starter wait (7 % of starts failed in a test
    that rewrote one such program non-stop on a busy machine). A program that is
    running cannot be opened for writing at all; it is counted as in use.
  * The bytes written are the bytes just read, so stopping at any point (Ctrl+C, power
    loss) leaves every file with its original content.
  * Stays on the filesystem of each DIR; never follows symlinks.

usage: disk-refresh.py [options] DIR [DIR ...]
  --older-than DAYS   refresh files not written for this many days (default 21)
  --dry-run           change nothing; report how much is old
  --duty PERCENT      work only about this share of the time (default 100)
  --max-minutes N     stop after N minutes
  --max-gib N         stop after rewriting N GiB
  --immutable DIR     never-modified tree: also refresh files that are in use (repeatable)
  --exclude DIR       skip this tree (repeatable)
  --quiet             print only the summary
"""
import argparse, errno, fcntl, os, signal, stat, sys, time

CHUNK = 4 << 20
PIECE = 1 << 20      # per write-open when no lease can be had (see Safety)
LOADERS = ("ld-linux", "ld-musl", "ld.so", "ld64.so")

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

n = dict(seen=0, old=0, done=0, shared=0, in_use=0, denied=0, changed=0, interrupted=0, errors=0)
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

def same(now, st, ctime=True):
    """is this open file the one looked at earlier, and untouched since?"""
    return stat.S_ISREG(now.st_mode) \
        and (now.st_ino, now.st_dev, now.st_size, now.st_mtime_ns) == (st.st_ino, st.st_dev, st.st_size, st.st_mtime_ns) \
        and (not ctime or now.st_ctime_ns == st.st_ctime_ns)

def skip_reason(e):
    if e.errno in (errno.ETXTBSY, errno.EBUSY):
        return "in_use"
    if e.errno in (errno.EACCES, errno.EPERM, errno.EROFS, errno.ELOOP, errno.ENOTSUP):
        return "denied"
    if e.errno == errno.ENOENT:
        return "changed"
    return "errors"

def warm(path):
    """read the file's data once, read-only: slow for old data, and nobody is kept out"""
    fd = os.open(path, os.O_RDONLY | os.O_NOFOLLOW | os.O_CLOEXEC)
    try:
        for start, length in extents(fd, os.fstat(fd).st_size):
            pos = start
            while pos < start + length and not stop:
                got = len(os.pread(fd, min(CHUNK, start + length - pos), pos))
                if not got:
                    break
                pos += got
    finally:
        os.close(fd)

def refresh_in_use(path, st):
    """--immutable trees only: the file is open or mapped elsewhere, so no lease. Data
    files and shared libraries are written back one piece per write-open; anything that
    could be started as a program is left alone."""
    name = os.path.basename(path)
    library = name.endswith(".so") or ".so." in name
    if name.startswith(LOADERS) or (st.st_mode & 0o111 and not library):
        return "in_use"      # could be started as a program: see Safety
    flags = os.O_NOFOLLOW | os.O_CLOEXEC
    total, first = 0, True
    rfd = os.open(path, os.O_RDONLY | flags)
    try:
        if not same(os.fstat(rfd), st):
            return "changed"
        for start, length in extents(rfd, st.st_size):
            pos = start
            while pos < start + length:
                if stop:
                    return "interrupted"
                data = os.pread(rfd, min(PIECE, start + length - pos), pos)
                if not data:
                    break
                wfd = os.open(path, os.O_WRONLY | flags)
                try:
                    # ctime moves with our own first write; the times are put back after
                    # every piece, so the modification time stays comparable throughout
                    if not same(os.fstat(wfd), st, ctime=first):
                        return "changed"
                    if os.pwrite(wfd, data, pos) != len(data):
                        raise OSError(errno.EIO, "short write")
                    os.utime(wfd, ns=(st.st_atime_ns, st.st_mtime_ns))
                finally:
                    os.close(wfd)
                first = False
                pos += len(data)
                total += len(data)
        n["shared"] += 1
        return total
    finally:
        os.close(rfd)

def refresh(path, st, leased_only):
    """returns the number of bytes rewritten, or a key of n naming why it was skipped.
    leased_only: outside --immutable trees, where a file in use is left alone"""
    global lease_break
    flags = os.O_RDWR | os.O_NOFOLLOW | os.O_CLOEXEC
    chmodded = False
    try:
        warm(path)
        if stop:
            return "interrupted"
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
        return skip_reason(e)
    try:
        now = os.fstat(fd)
        # the chmod above moves ctime
        if not same(now, st, ctime=not chmodded):
            return "changed"
        lease_break = False
        try:
            fcntl.fcntl(fd, fcntl.F_SETLEASE, fcntl.F_WRLCK)
        except OSError as e:
            if e.errno not in (errno.EAGAIN, errno.EACCES):
                return "errors"
            if leased_only:
                return "in_use"
            os.close(fd)
            fd = -1
            return refresh_in_use(path, st)
        total = 0
        try:
            for start, length in extents(fd, now.st_size):
                pos = start
                while pos < start + length:
                    if stop:
                        return "interrupted"
                    if lease_break or fcntl.fcntl(fd, fcntl.F_GETLEASE) != fcntl.F_WRLCK:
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
            # even after a partial pass: the content is unchanged, so the old times are still
            # right. Closing gives the lease back; no unlock first (see Safety).
            try:
                os.utime(fd, ns=(st.st_atime_ns, st.st_mtime_ns))
            except OSError:
                pass
    except OSError as e:
        return skip_reason(e)
    finally:
        if fd >= 0:
            os.close(fd)

def pause(seconds):
    """sleep, but notice a stop signal within half a second (a shutdown must not wait for us)"""
    end = time.monotonic() + seconds
    while not stop:
        left = end - time.monotonic()
        if left <= 0:
            break
        time.sleep(min(left, 0.5))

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
        leased_only = not any((dirpath + os.sep).startswith(i) for i in immutable)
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
            result = refresh(path, st, leased_only)
            if isinstance(result, int):
                n["done"] += 1
                b["done"] += result
            else:
                n[result] += 1
            if duty < 1:
                pause(min(30.0, (time.monotonic() - t) * (1 - duty) / duty))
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
    print(f"{n['done']} files ({b['done'] / (1 << 30):.2f} GiB) rewritten of {n['old']} old ones in {mins:.1f} min"
          + (f" ({n['shared']} of them while in use)" if n["shared"] else "") + "; "
          f"skipped: {n['in_use']} in use, {n['denied']} not permitted, {n['changed']} changed meanwhile, "
          f"{n['interrupted']} interrupted, {n['errors']} errors"
          + ("; stopped early (signal)" if stop else "; stopped early (budget)" if over_budget() else ""))
sys.exit(3 if stop else 0)   # 3: stopped by a signal, the pass is not complete
