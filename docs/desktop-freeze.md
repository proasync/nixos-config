# Desktop freezes, stalls and crashes (Awesome / SomeWM)

What to do when the desktop stops responding, slows down or the session
suddenly ends, what to collect afterwards, and what past incidents turned out
to be. Mostly written on proasync-laptop: ASUS Zenbook S 13 (UX5304MA), Intel
Meteor Lake iGPU, 30 GB RAM, zram swap only (no disk swap), X on VT 2, picom
`glx` backend. work-desktop's SomeWM incidents are here too (2026-10-21/23).

## When it freezes — try in this order

Each step either fixes it or tells us more. Pressing power is the last step,
not the first.

1. **Mod+Shift+P** — restart picom (`scripts/picom-restart.sh`). If the screen
   comes back, the compositor had stalled; its log is kept (see below).
2. **Text console: Ctrl+Alt+F3.** The F-row on this ASUS may be in hotkey
   (media) mode, so if nothing happens try **Fn+Ctrl+Alt+F3**. On the POK3R
   F3 is **Ctrl+Alt+Fn+3**. On either keyboard **Ctrl+Alt+CapsLock+3** works
   too (keyd maps CapsLock+3 → F3). Log in, then:
   - `pkill -x picom`, back to the desktop with **Ctrl+Alt+F2** (or
     Fn/CapsLock+2). Desktop works again → it was picom.
   - Still stuck → `top` (anything at 100 % CPU? memory full?), then
     `kill -HUP $(pgrep -x awesome)` restarts Awesome and keeps the windows.
3. **Magic SysRq** (enabled: `kernel.sysrq = 1` in
   `hosts/proasync-laptop/configuration.nix`). SysRq is the Print Screen key
   — **Fn+P** on the POK3R. Hold **Alt**, tap PrtSc (Fn+P) and let go of it,
   then, still holding Alt, tap the letter. Let go of Fn before the letter:
   the Fn layer can turn letters into other keys. Nothing appears on screen;
   the effect itself (or a `sysrq:` line in `journalctl -k`) is the feedback.
   - **R** takes the keyboard back from X → retry step 2.
   - **W** dumps blocked tasks to the kernel log — tells us whether X or picom
     is stuck in the GPU driver. Wait ~10 s before rebooting so it is saved.
   - **F** runs the OOM killer once — the fix when memory is full.
   - Last resort instead of holding power: **R E I S U B**, Alt held the whole
     time, a few seconds between letters (syncs and unmounts disks, then
     reboots). If a letter does nothing, tap Fn+P again before it.
   Verified 2026-10-09: Alt, Fn+P, H logs `sysrq: HELP` in `journalctl -k`.
4. **Short press on power** — clean shutdown via logind (works as long as the
   kernel is alive). **Holding** power is a hard power-off.

## Black screen, and why nothing asks for a password

There is no lock screen (removed 2026-12-14, by choice): nothing locks by itself and nothing
asks for a password after login. **Super+X, k** gives a black screen instead
(`home/dotfiles/awesome/curtain.lua`, Awesome and SomeWM): any key or mouse click brings the
desktop back; moving the mouse does not. In niri, k turns the monitors off and any input wakes
them.

**The black screen stays.** Another program may have held the keyboard when it came down (an
open menu). Click once or twice, or press Esc and then another key. Last resort: **Ctrl+Alt+F3**
(key variants in step 2 above), log in on the text console, run one of these, and go back
with **Ctrl+Alt+F2**:

- Awesome: `pkill -HUP -f awesome-wrapped` (Awesome restarts in place, the windows stay)
- SomeWM: `somewm-client reload`

**A host that has not pulled this change** still starts the password lock on k. Locked out
there: text console as above, `pkill i3lock` (`pkill swaylock` under niri or SomeWM). That
lock typed in the session's layout (us or se, Mod+space), not the login screen's us, and the
key that woke a dark screen landed in the password field.

`pgrep xss-lock`, `pgrep i3lock` and `pgrep swaylock` must each print nothing.

## Afterwards — what to collect

```sh
journalctl --list-boots | tail -3            # which boot froze (-1 = previous)
journalctl -b -1 -p warning -o short-iso | tail -50
journalctl -b -1 -k -o short-iso | grep -iE 'i915|gpu|hang|oom|sysrq|blocked'
journalctl -b -1 -o short-iso | grep -iE 'memory pressure|too slow|main loop'
journalctl -b -1 -o short-iso | grep -E 'Power key|Powering off'  # clean or hard off
journalctl -b -1 -u earlyoom -o short-iso | grep -iE 'sending|killed'  # what earlyoom killed
ls -lt ~/.cache/picom/                       # picom log of the frozen session
```

The last lines before a gap in the journal date the freeze; note what was
started just before it.

## Slow, or hangs every few seconds — measure it live

For "everything is sluggish / freezes for a moment every ~30 s" while the
machine still responds (any session: Awesome, SomeWM, niri). Measure **while it
is happening**; afterwards the numbers look normal. Background: this laptop's
NixOS runs from an **external USB SSD** (`sda`, SSK SSD, USB 10 Gb/s, UAS), so
any stall of that disk freezes every app that writes, the desktop included.

Already in place (don't re-investigate): `usbcore.autosuspend=-1` (the root
SSD must never autosuspend), the Intel Sensor Hub blacklist (its firmware timed
out every ~30 s and wedged i915 — the *previous* "hangs every 30 s", fixed;
check with `lsmod | grep -i ish`, should be empty), zram + earlyoom.

```sh
uptime; top -b -n 2 -d 2 | grep '%Cpu' | tail -1   # high "wa" (iowait) → disk; high "us" → CPU, next line
ps -eo pcpu,etime,pid,args --sort=-pcpu | head -15 | cut -c1-150   # who burns CPU, and since when
cat /proc/pressure/io      # "full avg10" = % of time programs were blocked on disk
free -h                    # memory full? → see OOM section below
ps -eo stat,wchan:20,comm | awk '$1 ~ /^D/'        # who is blocked; …+flush-8:0 = writes to sda stuck
journalctl -k -b | grep -iE 'uas|reset|I/O error|blocked for more'   # USB/disk errors

# disk, per second for 30 s: written MB/s and requests in flight (read/write)
p=$(awk '$3=="sda"{print $10}' /proc/diskstats); for i in $(seq 30); do sleep 1
  c=$(awk '$3=="sda"{print $10}' /proc/diskstats)
  echo "$i  $(( (c-p)*512/1048576 )) MB/s  inflight $(cat /sys/block/sda/inflight | xargs)"; p=$c; done

# latency of small "must be on disk" writes (what editors/browsers do constantly)
dd if=/dev/zero of=~/.cache/lat bs=4k count=100 oflag=dsync; rm ~/.cache/lat
```

How to read it:

| Measurement | Healthy | Seen 2026-10-14 (bad) |
| --- | --- | --- |
| `wa` in top | a few % | 49 % |
| IO pressure `full avg60` | ≈ 0 | 66 |
| writes in flight with 0 MB/s moving | never for seconds | 11–22 requests stuck 2–3 s, ~29 s apart |
| `dd … oflag=dsync`, 100 writes | ≲ 0.3 s | 1.8 s (18 ms each) |

Three times now (2026-10-14, 2026-11-12, 2026-12-07) the slow phase started at a cold boot,
lasted 10–15 minutes and ended by itself. If you can, **wait it out instead of holding power**:
a forced power-off makes the next boot replay the journal on the same slow disk (38 s on
2026-11-12) and risks filesystem damage. No trigger found: the sessions before the three slow
boots ended with a clean shutdown, wrote an ordinary 4–5 GB, and the laptop had been off for
4 h, 3.5 h and 41 h; boots after 60–70 h off were fine. About 3 of 65 boots, 29 and 25 days
apart. The drive is healthy and fast otherwise, so this is something it does after some
power-ons, not wear. It is still the drive that answers slowly in those minutes, not software
overloading it: on 2026-12-07 it was busy for about 600 of the first 690 seconds and moved
only 7 GB (it does 400–900 MB/s). If the experiment below does not help, the remaining fix is
hardware: a different external SSD (a clone, no repartitioning). Not the internal NVMe:
Andreas does not want Windows and NixOS partitioned onto one drive (bad experience, 2026-12-07).

### What was it waiting for? (the recorder, laptop, since 2026-12-16)

`journalctl -t slow-probe --since "20:40" --until "20:50"` (add `-b -1` for the boot before).
The service `slow-probe` (`scripts/slow-probe.py`) writes a line every 15 s while something
is slow, and one every five minutes otherwise:

```
wait cpu 2% io 47% mem 0% | load 4.2 | free 26.8G zram 0.0G | sda read 512/s 41.8ms write 30/s 121.0ms busy 68% | cpu: code 35%, node@pagoda-monorepo 12% | disk: mysqld r3.1 w0.2
```

`wait` is the share of the last 10 s in which some task waited for CPU, disk or memory;
`node@pagoda-monorepo` is a process named by its working directory, which tells the Claude
sessions and repositories apart; `disk:` is MiB/s read and written per process. After a hard
power-off the last minutes can be missing (the journal is written out every five minutes);
a short press on power keeps them.

### Old data reads slowly (measured 2026-12-07)

The same drive, the same minute, the same kind of files (16 KiB–2 MiB, read with O_DIRECT):

| Written | MB/s | ms per file: p90 | p99 | max |
| --- | --- | --- | --- | --- |
| December 2026 (this week) | 101 | 1.7 | 6 | 37 |
| November 2026 | 53 | 5 | 52 | 89 |
| February–October 2026 | 10–28 | 3–36 | 30–120 | 80–290 |

Writing is not the weak spot: 40 GiB sequentially in 70 s (610 MB/s, no cliff), 2,000–4,400
random 16 KiB writes a second, 1,000–1,350 synchronous ones, and a copy of 1.8 GB of small
files in 26 s without disturbing anything. So a job that reads a lot of *old* files crawls and
holds everything else up: a full `yarn install` from the yarn cache (files from February on)
took 885 s on 2026-12-07, and the Nix garbage collection reads the metadata of paths older
than 30 days. Measure again with `scripts/disk-read-age.py DIR…` (read-only, own files).


**Rewriting restores the speed** (same day, 500 files each, written February–September):

| | MB/s | p90 | p99 | files over 20 ms |
| --- | --- | --- | --- | --- |
| Old files, first read | 12–14 | 18–24 ms | 104–135 ms | 46–55 of 500 |
| The same files read again (twice) | 15 | 16–18 ms | 104 ms | 43–47 |
| After writing the same bytes back | **174** | 0.8 ms | 2.5 ms | 0 |

So the drive does not need replacing; its old data needs rewriting now and then. It does not
refresh data by itself, and reading alone does not help. Data turns slow within about a month
(November's files were already at half speed in early December).

`scripts/disk-refresh.py DIR…` does the rewriting: every file not written for 21 days gets
its own bytes written back in place, times restored; only the inode change time moves, which
marks the file as fresh for the next run. It first reads the file through a read-only
descriptor (the slow part, keeps nobody out), then writes it back from memory while holding a
kernel write lease: nobody else has the file open, and anyone who opens or starts it meanwhile
waits the millisecond it takes. Files in use are skipped. `--dry-run` shows how much is old,
`--duty 25` keeps it to a quarter of the time, Ctrl+C is safe at any point (exit status 3).
Under `--immutable /nix/store` data files and shared libraries that running programs have
mapped are rewritten too, a piece at a time; programs that are in use are left alone, because
starting a file fails with "Text file busy" while it is open for writing. One gap remains: for
some ten microseconds per file nothing holds a starter back (0.03–0.08 % of starts failed in
tests that rewrote one program non-stop and started it 400 times a second; a real pass opens
each file once). Tested on copies: content, size, holes, mode, links, owner, times and xattrs
identical; a writer arriving mid-file waited 4 ms and kept its change. The first `git status`
in a repo afterwards re-checks the files once.

State on 2026-12-07: the first pass, over `~/.cache/yarn`, rewrote 5.10 million files
(63.2 GiB) in 300 minutes at `--duty 25` and nice 19, the disk about 9 % busy; nothing
skipped, no errors. Afterwards the whole cache reads at 195–308 MB/s
(`scripts/disk-read-age.py ~/.cache/yarn`; old months read at 10–28 MB/s before). 63 GiB is
an eighth of one full drive write, and the flash is rated for 3000, so wear is no concern.
The estimate beforehand (12 GiB, from a capped sample) was five times too low: run
`--dry-run` to the end before promising a duration.

Still old: `~/dev/pagoda-monorepo` (14.4 of 20.2 GiB) and `~/dev/proasync-monorepo` (all
7.6 GiB), the rest of the home directory, and the system side. Most of the two repos is
`node_modules` in Claude worktrees (11.6 GiB, a full copy per worktree), a Rust `target`
folder (5.9 GiB) and leftovers in pagoda's `.git/subtree-cache` (3.9 GiB in 1.03 million
files: one folder per `git subtree` run, never reused). The whole disk holds 244 GB in 12.9
million files.

**The system side, 2026-12-16.** System files written in November read at 18–20 MB/s (p90
17 ms, p99 84–92 ms; `scripts/disk-read-age.py /nix/store`), December's at 120–130 MB/s, and
the same sample read the same 25 minutes later, so this is no warm-up effect. Age is not the
whole story (store files from October and home files from June–September read fast that
evening), but what is slow stays slow until rewritten. Every boot reads the system from that
data. The same services, seconds to start at boot:

| Boot | home-manager | httpd | mysql | docker | postgresql |
| --- | --- | --- | --- | --- | --- |
| 2026-10-29 | 3.7 | 2.6 | 2.1 | 6.2 | 0.8 |
| 2026-11-12 | 3.1 | 2.3 | 2.4 | 3.2 | 0.5 |
| 2026-11-25 | 6.6 | 2.7 | 2.6 | 4.9 | 1.2 |
| 2026-12-05 | 17.7 | 14.5 | 11.8 | 18.4 | 4.1 |
| 2026-12-16 morning | 28.9 | 25.4 | 21.1 | 34.7 | 13.4 |
| 2026-12-16 20:49 | 35.0 | 30.2 | 22.5 | 46.7 | 11.3 |

In the first six minutes of that last boot the disk answered 56,000 reads in 42 ms on average
(normal: under 1 ms) and programs waited for it half the time. Andreas does not notice the
services (they start behind the login screen); he notices the minutes after login.

Since 2026-12-16 the laptop runs the refresh itself (`hosts/proasync-laptop/configuration.nix`,
service `disk-refresh`): half an hour after a boot, at most one complete pass in six days,
the store first (`--immutable /nix/store`, writable in the service's own mount namespace
only), then the rest of the disk, a quarter of the time each. Before it touches anything it
rewrites one small package and has Nix compare it with its recorded hash.

```sh
sudo systemctl start --no-block disk-refresh    # now instead of 30 min after the boot
journalctl -fu disk-refresh                     # progress, one line every 30 s
sudo systemctl stop disk-refresh                # safe at any moment; continues after the next boot
nix store verify --all --no-trust               # afterwards: every store path against its hash
```

Not covered: a program's own file while the program runs (Chrome, VS Code, the daemons: they
are refreshed in a pass during which they happen not to run, or replaced by the next update),
and files a database holds open. Not shown yet: that this is what makes the slow spells after
a boot. To judge it, compare the table above and the first minutes' `slow-probe` lines with a
boot after the first complete pass.

In a slow phase every synchronous write takes 20–50 ms instead of under 1 ms, so whatever
commits often suffers most. Since 2026-12-07 the weekly Nix garbage collection waits 20
minutes after it is triggered (`modules/common.nix`), so it no longer runs during login on
the first boot of the week. `systemd-analyze blame | head` shows what took long in this boot.

Disk looks bad → check the SSD's health (temperature, wear, error counts):
`nix shell nixpkgs#smartmontools -c sudo smartctl -a -d sat /dev/sda`. The `-d sat` is
needed: without it smartctl stops at "Unknown USB bridge [0x090c:0x2320]" (the SSD's
SM2320 controller is not in its database). Also try another USB-C port, no hub, and feel
whether the SSD is hot.

SMART baseline, 2026-11-12 (SSK Portable SSD 512GB, firmware FWX1015A) — **healthy**, so
the slow phases are not a dying drive. Compare a later reading against these:

| Attribute | Value | Meaning (Silicon Motion's usual numbering; smartctl says "Unknown") |
| --- | --- | --- |
| 5 / 196 reallocated, 181 / 182 program/erase fails, 187 uncorrectable, 1 read errors | all 0 | any rise = the flash is failing |
| 161 spare blocks | 100 | percent left |
| 167 average erase count, 168 rated | 31 of 3000 | about 1 % worn |
| 169 / 231 life left | 99 | percent |
| 194 temperature | 45 °C, lifetime max 66 °C | warm, never at a throttling level |
| 9 hours, 12 power cycles | 1906 h, 432 | |
| 192 unexpected power losses | 382 | see below |

382 of 432 power cycles count as unexpected power loss: the kernel does not send a USB disk
a stop command at shutdown (`/sys/class/scsi_disk/0:0:0:0/manage_shutdown` is 0), so the
drive just loses power. Data is safe (the write cache is flushed first), but the drive's
firmware has to recover its internal tables at the next start. Whether that is behind the
slow phases after a cold boot is **unproven** (it happens at nearly every boot, the slow
phase three times).

**Experiment since 2026-12-07** (`hosts/proasync-laptop/configuration.nix`): a udev rule sets
`manage_shutdown` to 1 for this SSD, so the kernel sends it a stop command at power-off (not
at reboot). Check and judge:

- `cat /sys/class/scsi_disk/0:0:0:0/manage_shutdown` prints 1. Right after the `nrs` that
  installed the rule it still printed 0 (2026-12-07): the rule only runs on a device event.
  `sudo udevadm trigger -c change /sys/class/scsi_disk/0:0:0:0` sets it at once; whether a
  boot sets it by itself is still to be seen after the next start. Without root,
  `udevadm test --action=change /sys/class/scsi_disk/0:0:0:0` shows that the rule matches.
- Does the drive notice? Read attribute 192 (`… smartctl -A -d sat /dev/sda | grep '^192'`),
  shut down and start a few times, read again: it should no longer rise by one per shutdown.
- Does it help? Only time tells: slow phases came about every four weeks, so one in
  January 2027 or later with the rule active means it did not.
- Power-off hangs at the very end or prints SCSI errors → remove the rule, `nrs`. Data is
  flushed before the stop command, so this cannot lose any.

Disk looks fine but the screen stutters → graphics. Caveat: the kernel worker
`kworker/…+i915_flip` also shows state `D` for a moment during every normal
frame, so sampling it is **not** proof of a stall unless it stays `D` for
seconds. The usual suspect on Intel laptop panels is Panel Self Refresh (PSR).
Test with `boot.kernelParams = [ "i915.enable_psr=0" ]` in
`hosts/proasync-laptop/configuration.nix` (`nrs` + reboot; NixOS disables the
systemd-boot command-line editor, so there's no one-off test). PSR saves about
0.2–0.6 W, only while the picture is completely still — roughly 3–5 % of
battery (~15–25 min per charge at the ~9.5 W this laptop draws in normal use).
Middle ground if PSR is the cause: `i915.enable_psr=1` (keeps PSR1, drops the
buggier PSR2). Battery draw for before/after comparisons:
`cat /sys/class/power_supply/BAT*/power_now` (µW).

### SomeWM itself busy

Everything slow after the screens wake, but no disk or memory pressure: check
SomeWM and how many processes it starts.

```sh
p=$(pgrep -x .somewm-wrapped); t0=$(awk '{print $14+$15}' /proc/$p/stat)
n0=$(cut -d' ' -f5 /proc/loadavg); sleep 5
t1=$(awk '{print $14+$15}' /proc/$p/stat); n1=$(cut -d' ' -f5 /proc/loadavg)
echo "SomeWM CPU $(( (t1-t0)*100/$(getconf CLK_TCK)/5 ))%, new processes in 5 s: $((n1-n0))"
somewm-client eval 'collectgarbage() return math.floor(collectgarbage("count")/1024) .. " MB Lua"'
```

| Measurement | Healthy | Seen 2026-10-21 (bad) |
| --- | --- | --- |
| SomeWM CPU | a few % | 28 % |
| new processes in 5 s | ~40 | 317 (~33 `playerctl` a second) |
| SomeWM Lua memory | ~16 MB | 257 MB |

`somewm-client reload` rebuilds SomeWM's Lua side and keeps every window, which
clears anything that piled up in Lua (timers, widgets).

## Session suddenly gone (back at the login screen)

The compositor (SomeWM) crashed and took the session with it. Its stderr log
(`~/.local/share/sddm/wayland-session.log`) is overwritten at the next login,
so the core dump is the evidence:

```sh
coredumpctl list --since yesterday                 # .somewm-wrapped, SIGABRT = an assertion
coredumpctl info <PID> | sed -n '/Stack trace of thread <PID>/,/^$/p'
# the assertion text, read from the dump:
nix shell nixpkgs#gdb -c coredumpctl debug <PID> \
  --debugger-arguments='-batch -ex "x/s (char*)__abort_msg + 4"'
journalctl --user -t somewm-screens -n 10          # monitors removed just before?
```

## One monitor stays black after the screens were off (work-desktop)

Everything looks fine from the computer: `wlr-randr` and `wlopm` list the
output as on, `grim -o DP-1 shot.png` shows its windows, the kernel calls the
port connected with link status good. The monitor just gets no picture.

This is the forced-connected DisplayPort port (`video=DP-1:e`, see
[configuration.nix](../hosts/work-desktop/configuration.nix)). When the monitor
on it sleeps and drops out, amdgpu stands in an emulated sink; for HDMI and DVI
that sink still gets a real signal, for DisplayPort it is `SIGNAL_TYPE_VIRTUAL`
(`emulated_link_detect` in `amdgpu_dm.c`): nothing is sent, so the monitor never
wakes, and the driver waits for a monitor that is asleep. None of these brought
it back: a mode set (`wlr-randr --mode` to 59.94 Hz and back), switching the
monitor off and on, `echo 1 > /sys/kernel/debug/dri/0000:01:00.0/DP-1/trigger_hotplug`,
replugging the DP→HDMI adapter. **A reboot does.**

Prevention: idle screen-off leaves DP-1 on (`idle_off` in
[configs/work-desktop/somewm.lua](../home/dotfiles/awesome/configs/work-desktop/somewm.lua),
used by swayidle in rc.lua), so that monitor never sleeps. Untested: hibernation
or suspend switch every monitor off, so the middle one may stay black after a
resume too.

## picom logging

picom is always started through
[picom-restart.sh](../home/dotfiles/awesome/scripts/picom-restart.sh) (Awesome
autostart, Mod+Shift+P, `tv-mirror.sh`, `picom-toggle.sh`). It logs at `info` to
`~/.cache/picom/picom-<start time>.log` and keeps the newest 10, so a restart
or reboot does not overwrite the log of the run that froze. For more detail on
one run: `PICOM_LOG_LEVEL=debug ~/.config/awesome/scripts/picom-restart.sh`.

## Past incidents

| When | Symptom | Finding |
| --- | --- | --- |
| 2026-10-08 ~09:46 | Cursor moved; clicks, keys, workspace switching and Ctrl+Alt+F3 did nothing. Short power press → clean shutdown. | Kernel alive. No GPU hang, OOM, crash or display change in the logs; nothing logged for ~3.5 min after VS Code + `yarn dev:client` were started. Cause unknown — suspects: picom `glx` stall, X server blocked, or a client stuck holding an X grab. picom had no log then. Ctrl+Alt+F3 may simply have needed Fn. |
| 2026-10-08 ~21:26 | Total freeze, power held. | **Out of memory.** journald "Under memory pressure", libinput "your system is too slow", Awesome main loop 6.4 s, InnoDB memory-pressure event — then nothing. No swap, so the kernel thrashed instead of killing a process. The process using the memory is not identifiable from the logs. |
| 2026-10-14 ~20:30 (SomeWM, 3 min after boot) | Extremely slow, hangs every ~30 s; first time since the Sensor Hub fix. | **Disk stalls on the USB root SSD**: iowait 49 %, IO pressure full avg60 66 %, `flush-8:0` blocked, small writes stuck 2–3 s with nothing moving, ~29 s apart. No USB/UAS errors, TRIM fine, 47 % full; reads fast (900 MB/s), small sync writes slow (18 ms). Calm again 16 min after boot. `i915_flip` sampling was inconclusive (see caveat above). **No change made** — decision: measure live next time. SMART was read on 2026-11-12: healthy. |
| 2026-11-12 15:50–16:00 (Awesome) | After weeks without trouble: everything took minutes right after login; power held twice (shutdown also crawled). The next boot was slow too, then normal. | **Same USB-SSD slow phase, ~10 min, spanning a reboot.** No USB/UAS/I/O errors, no memory pressure, no trim/gc/rebuild that day (last 11-09). Bad boot: log gaps of 10–20 s, Awesome main loop 2.3 s. Next boot: ext4 journal replay took **38 s** (normally ~1 s), initrd 46.6 s, writes avg 78 ms since boot; ESP dirty bit auto-fixed. By 16:03 the disk was fast again (100 dsync writes 0.08 s, 423 MB/s direct write). So the drive itself stalls for minutes regardless of software; the forced power-off only added the journal replay. SMART read that evening: healthy (baseline above). |
| 2026-11-25 15:40–15:44 (laptop, Awesome) | Very slow; Chrome tabs, VS Code windows, Claude sessions and the tray icons closed one after another, memory still full. Restarted. | **Out of memory, and earlyoom killed the wrong things.** Available RAM 3 %, zram swap 90 % full (14.3 of 15.8 GB). The VS Code process tree (all windows, their Claude sessions and what those start) peaked at 27.2 GB RAM + 12.1 GB swap after 6 h. Trigger: a Claude session in pagoda-monorepo started the whole test suite (`yarn test` = `turbo run test`, 24 tasks) at 15:38; first kill 15:40:35. The same run takes 60 s without trouble on a fresh boot, so memory was already nearly full; **what held it is unknown** (nothing records memory per process). earlyoom sent 20 SIGTERMs in 3 min, all to small processes: Chrome/VS Code renderers (`oom_score_adj` 300), then GPU processes, nm-applet, blueman, udiskie (200); together about 2 GB. Claude, the extension hosts and everything they start have 0, so the test workers were never chosen. The new project opened at 15:25 (proasync-gambling) ran only small commands before the first kill. Fixed the same day: earlyoom now kills the largest process (see below). |
| 2026-12-01 ~13:10–15:50 (laptop, Awesome) | Slow for a couple of hours, no freezes. | **CPU, not disk or memory.** A Claude session in proasync-gambling ran `trav backtest` in the background: 13 worker processes at 80 % each on 14 threads for 2 h 40 min, load average 16, CPU 93 % user. Under sustained all-core load this laptop clocks down to about 1.2 GHz (of 4.8) at 77 °C, so everything else crawls. Disk idle (writes 0 ms), 12 GB RAM available, swap unused. Long CPU jobs: start them with `nice`, or with fewer workers than threads. |
| 2026-12-07 09:46–09:57 (laptop, Awesome, a Monday) | Incredibly slow from boot for about 11 minutes, then normal. | **USB-SSD slow phase again, with the weekly Nix garbage collection running into it.** No USB/I/O errors, filesystem clean, memory free. I/O pressure "full" 28 % over 5 minutes; writes since boot averaged 54 ms. `nix-gc.service` started 13 s after boot (persistent weekly timer) and took **11 min 10 s** for 14,808 store paths (13.4 GiB); on 2026-11-16 13,141 paths took 48 s. Its deletions stalled for whole minutes (09:48–09:49: 70 a minute; none at all in 09:51 and 09:53), then 6,505 in the one minute 09:56 and it was done: the disk recovered by itself and the collection finished at once. By 09:58 writes were at 0 ms. Docker took 30 s to start (median 5 s). Change: the collection now waits 20 minutes (see the slow-disk section). The disk's slow phase itself is not fixed. |
| 2026-12-07 13:31–13:46, then from 14:18 (laptop, Awesome) | Unusually slow again after hours of use; a VS Code window took minutes to open. | **Two jobs from other Claude sessions, one after the other.** 13:31–13:46: the pagoda session ran a full `yarn install` into a new git worktree (195,000 files, 2.5 GB, "Done in 885.71s") together with `tsc` and vitest; I/O pressure "full" 65 % over 5 minutes, the disk 81 % busy at 9 MB/s, reads 30 ms and writes 42 ms each; normal within seconds of the install ending. From 14:18: `trav backtest --workers 10` in proasync-gambling (CPU, as on 2026-12-01), reniced to 19 at 14:41. In between, my own disk tests added a few minutes of load. Finding of the day: this SSD reads old data several times more slowly than new data (see "Old data reads slowly"). |
| 2026-12-10 08:34 and 12:25 (laptop, Awesome) | Locked out: the lock screen came up by itself and refused the password (five tries 08:51–08:56), ended with the power key. Andreas reports several such restarts; the log shows this one. | **xss-lock locked whenever the screens turned off.** `xset s off` only stops X's idle timer; when DPMS powers the screens down after 10 min the X server force-activates the screensaver, and xss-lock runs the locker on that. Log: i3lock started 08:34:50, ten minutes after login. Shown on the live session with a stand-in locker (a script writing a file): `xset dpms force off` started it within 0.1 s, screensaver timeout 0. Fix: xss-lock no longer runs; the power menu calls `scripts/lock.sh` itself. Why the password failed is **not known** (pam_unix: wrong password). The log has failed tries on five days since October, 1–2 each before this one (a lock opened at the first try leaves no trace); candidates: the key that wakes the screen lands in the field, or the session layout differs from the login screen's. **2026-12-14:** the password lock is gone altogether; k gives a black screen without a password (section above). |
| 2026-12-16 20:15–21:05 (laptop, Awesome) | Froze completely about half an hour after a cold boot (power key 20:49), then extremely slow after the restart, locking up now and then. Fine for a long time before, and that morning. | **Not explained in full.** Measured after the restart: 56,000 reads at 42 ms on average in the first six minutes, programs waiting for the disk half the time, calm from about 21:05; system files from November read at 18–20 MB/s (see "The system side"). The boot itself was like the morning's (same service start times), and the log holds nothing about the freeze at 20:43–20:49: no kernel message, no memory shortage, a clean 8-second shutdown. Two things made the minutes after 20:57 worse: my own read test, and at 21:03 a `turbo run test` from the pagoda session (load 20, tasks waiting for CPU 67 % of the time). Done: `disk-refresh` service for the system side, and the `slow-probe` recorder so that the next one can be read off. |
| 2026-10-19 to 21 (work-desktop, SomeWM) | Very slow after the screens woke; windows piled up on one monitor. | **The monitors drop out when they sleep** (DP and HDMI, several times a day): Wayland removes the screen and moves its windows. Each return added another now-playing widget timer for the dead screen: ~66 after a few days, ~33 `playerctl` a second. Fixed: the timer stops with its screen (theme.lua), screen-restore.lua moves windows back. |
| 2026-10-23 ~09:09 (work-desktop, SomeWM) | Coming back in the morning, moving the mouse: session gone, back at the login screen, every window closed. | **SomeWM crashed** (SIGABRT) while wlroots removed DVI-D-1, which had disconnected as the monitors woke: `wlr_output_finish: Assertion wl_list_empty(&output->events.bind.listener_list)` (a SomeWM bug, not fixed in newer release/1.4 commits). Fix: the monitor ports are forced connected (`video=…:e` in `hosts/work-desktop/configuration.nix`), so monitors no longer drop out. |
| 2026-11-04 and 11-06 (work-desktop, SomeWM) | After the screens had been off (no sleep or hibernation), the middle monitor stayed black; the other two woke. | **Side effect of the forced ports**: a forced DisplayPort port sends a sleeping monitor nothing (see "One monitor stays black" above). Mode set, monitor power button, amdgpu `trigger_hotplug` and replugging the adapter did not help; a reboot did. Fix: idle screen-off leaves DP-1 on. |

## Out-of-memory protection (since 2026-10-09)

Set in `modules/common.nix`, all hosts:

- **`zramSwap`** — swap on a compressed RAM disk (zstd, up to 50 % of RAM).
  No partition, nothing written to the SSD. Idle pages compress ~3:1, so the
  laptop's 30 GB acts like roughly 40 GB, and memory filling up degrades
  gradually instead of thrashing. `zramctl` / `swapon --show` show it.
- **`services.earlyoom`** — when available RAM *and* free swap are both under
  10 %, kills the process holding the most RAM (`--sort-by-rss`, since
  2026-11-25). That can be a Chrome tab ("Aw, Snap!"), a test run or a Claude
  session: whatever is largest at that moment. The desktop (X, Awesome, picom,
  sddm, systemd, PipeWire, …) is on its `--ignore` list and is never chosen.
  Each kill shows a desktop notification and is logged: `journalctl -u earlyoom`.

Until 2026-11-25 earlyoom picked by the kernel's OOM score, where `oom_score_adj`
outweighs size: a 150 MB Chrome or VS Code renderer (300) or a tray applet (200) ranks
above a multi-GB process with 0, and Claude sessions, VS Code's extension hosts and
everything they start (node, test workers, dev servers) have 0. That day it closed 20
small processes and freed almost nothing. Checked with `earlyoom --dryrun` and a 1.5 GB
test process: the old arguments chose a Chrome renderer, the new ones the test process.
To see what it would choose right now, without killing anything:
`earlyoom --dryrun -m 99,1 -s 100,1 -r 0 --sort-by-rss 2>&1 | grep -m1 "to process"`
(Ctrl+C to stop).

Memory filling up — see who holds it, before it is gone:

```sh
free -h                                             # "available" and swap used
ps -eo rss,pid,comm --sort=-rss | head -15          # largest processes (KiB)
ps -eo rss,comm | awk '{s[$2]+=$1} END{for(c in s) printf "%6.1f GB %s\n", s[c]/1048576, c}' | sort -rn | head
systemd-cgtop -m --depth=5 user.slice               # per app (VS Code = one app-code-*.scope)
journalctl -u earlyoom -b -1 | grep sending         # afterwards: what was killed
journalctl -b -1 | grep "memory peak" | grep "G memory"   # afterwards: peak per unit
```

Integrated graphics have no VRAM of their own: WebGL/three.js buffers and
textures live in system RAM. Heavy three.js pages that recreate renderers or
scenes on hot reload without `dispose()` grow with every save — Chrome's task
manager (Shift+Esc) shows memory per tab, `renderer.info.memory` per scene.
