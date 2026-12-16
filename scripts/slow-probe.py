#!/usr/bin/env python3
"""Write down what the machine is waiting for, so a slow spell or a freeze can be read
off afterwards instead of guessed at (docs/desktop-freeze.md).

Every 15 s it looks at the kernel's pressure figures (share of the last 10 s in which
some task waited for CPU, disk or memory), the root disk's response times, and which
processes used the CPU and the disk. It prints a line when something is noteworthy and
one every five minutes otherwise. Runs as the system service slow-probe on the laptop;
read it with:  journalctl -t slow-probe --since "20:40" --until "20:50"

A line reads:
  wait cpu 2% io 47% mem 0% | load 4.2 | free 26.8G zram 0.0G | sda read 512/s 41.8ms
  write 30/s 121.0ms busy 68% | cpu: code 35%, node@pagoda-monorepo 12% | disk: mysqld r3.1 w0.2
(disk: MiB/s read and written per process; a name like node@dir is the process's
working directory, which tells the sessions and repositories apart.)
"""
import os, sys, time

INTERVAL = 15
HEARTBEAT = 300
TICK = os.sysconf("SC_CLK_TCK")
GENERIC = {"node", "python3", "python", "bash", "sh", "cargo", "rustc", "java", "ruby", "php", "make", "MainThread"}

def root_disk():
    """the whole disk under /, e.g. sda"""
    st = os.stat("/")
    dev = os.path.realpath(f"/sys/dev/block/{os.major(st.st_dev)}:{os.minor(st.st_dev)}")
    if os.path.exists(os.path.join(dev, "partition")):
        dev = os.path.dirname(dev)
    return os.path.basename(dev)

def pressure(kind):
    try:
        with open(f"/proc/pressure/{kind}") as f:
            return float(f.readline().split()[1].split("=")[1])
    except (OSError, IndexError, ValueError):
        return 0.0

def meminfo():
    out = {}
    with open("/proc/meminfo") as f:
        for line in f:
            k, v = line.split(":", 1)
            out[k] = int(v.split()[0])
    return out

def disk_stat(name):
    with open(f"/sys/block/{name}/stat") as f:
        return [int(x) for x in f.read().split()]

def processes():
    """pid -> (cpu ticks, bytes read, bytes written, label)"""
    out = {}
    for pid in os.listdir("/proc"):
        if not pid.isdigit():
            continue
        try:
            with open(f"/proc/{pid}/stat") as f:
                s = f.read()
            comm = s[s.index("(") + 1:s.rindex(")")]
            rest = s[s.rindex(")") + 2:].split()
            ticks = int(rest[11]) + int(rest[12])
        except (OSError, ValueError, IndexError):
            continue
        rd = wr = 0
        try:
            with open(f"/proc/{pid}/io") as f:
                for line in f:
                    if line.startswith("read_bytes:"):
                        rd = int(line.split()[1])
                    elif line.startswith("write_bytes:"):
                        wr = int(line.split()[1])
        except OSError:
            pass   # not ours to read unless root
        out[pid] = (ticks, rd, wr, comm)
    return out

def label(pid, comm):
    if comm in GENERIC:
        try:
            return f"{comm}@{os.path.basename(os.readlink(f'/proc/{pid}/cwd')) or '/'}"
        except OSError:
            pass
    return comm

def main():
    disk = root_disk()
    prev_d, prev_p, prev_t = disk_stat(disk), processes(), time.monotonic()
    last_line = 0.0
    while True:
        time.sleep(INTERVAL)
        now = time.monotonic()
        dt = now - prev_t
        d, p = disk_stat(disk), processes()
        psi = {k: pressure(k) for k in ("cpu", "io", "memory")}
        with open("/proc/loadavg") as f:
            load = float(f.read().split()[0])
        mem = meminfo()
        dr, dw = d[0] - prev_d[0], d[4] - prev_d[4]
        rlat = (d[3] - prev_d[3]) / dr if dr else 0.0
        wlat = (d[7] - prev_d[7]) / dw if dw else 0.0
        busy = (d[9] - prev_d[9]) / (dt * 10)
        free_pct = mem["MemAvailable"] / mem["MemTotal"] * 100
        notable = (psi["cpu"] >= 20 or psi["io"] >= 10 or psi["memory"] >= 2 or busy >= 50 or free_pct < 15
                   or (dr >= 50 and rlat >= 10) or (dw >= 50 and wlat >= 20))
        if notable or now - last_line >= HEARTBEAT:
            cpu, io = {}, {}
            for pid, (ticks, rd, wr, comm) in p.items():
                old = prev_p.get(pid)
                if not old:
                    continue
                name = None
                c = (ticks - old[0]) / TICK / dt * 100
                r, w = (rd - old[1]) / dt / (1 << 20), (wr - old[2]) / dt / (1 << 20)
                if c >= 5 or r >= 0.5 or w >= 0.5:
                    name = label(pid, comm)
                    if c >= 5:
                        cpu[name] = cpu.get(name, 0) + c
                    if r >= 0.5 or w >= 0.5:
                        a = io.get(name, (0, 0))
                        io[name] = (a[0] + r, a[1] + w)
            top_cpu = ", ".join(f"{n} {v:.0f}%" for n, v in sorted(cpu.items(), key=lambda kv: -kv[1])[:4]) or "-"
            top_io = ", ".join(f"{n} r{v[0]:.1f} w{v[1]:.1f}" for n, v in sorted(io.items(), key=lambda kv: -sum(kv[1]))[:3]) or "-"
            swap_used = (mem.get("SwapTotal", 0) - mem.get("SwapFree", 0)) / (1 << 20)
            print(f"wait cpu {psi['cpu']:.0f}% io {psi['io']:.0f}% mem {psi['memory']:.0f}% | load {load:.1f} | "
                  f"free {mem['MemAvailable'] / (1 << 20):.1f}G zram {swap_used:.1f}G | "
                  f"{disk} read {dr / dt:.0f}/s {rlat:.1f}ms write {dw / dt:.0f}/s {wlat:.1f}ms busy {busy:.0f}% | "
                  f"cpu: {top_cpu} | disk: {top_io}", flush=True)
            last_line = now
        prev_d, prev_p, prev_t = d, p, now

if __name__ == "__main__":
    try:
        main()
    except KeyboardInterrupt:
        sys.exit(0)
