{ config, pkgs, ... }:

# proasync-laptop — ASUS Zenbook S 13 UX5304MA
# (Intel Core Ultra 7 155U "Meteor Lake", Intel Arc iGPU, 2880x1800 OLED).
# Everything shared lives in modules/common.nix (system) and
# modules/dev-services.nix (databases/WordPress). Only genuinely
# laptop-specific settings belong here.

{
  imports = [
    ./hardware-configuration.nix
    ../../modules/dev-services.nix
    ../../modules/remote-access.nix   # Tailscale + tailnet-only SSH
    ../../modules/lan-dev-ports.nix   # Expo/Metro + training API for the phone
  ];

  # Enable full Magic SysRq for emergency recovery (Alt+SysRq+REISUB)
  boot.kernel.sysctl."kernel.sysrq" = 1;

  # ── USB root protection ────────────────────────────────
  # Root filesystem is on a USB SSD. Without this, USB power management
  # can suspend the drive during sleep, killing the root fs and freezing.
  boot.kernelParams = [ "usbcore.autosuspend=-1" ];

  # Experiment since 2026-12-07: tell the root SSD to stop before power-off.
  # The kernel does that for SATA disks but not for USB ones (manage_shutdown
  # is 0), so the SSD just loses power at every shutdown; it had counted 382 of
  # 432 power cycles as unexpected power loss (SMART attribute 192). Data was
  # never at risk (the cache is flushed first), but the drive has to recover its
  # tables at the next power-on, and its 10-15 minute slow phases have only
  # ever started at a cold boot. Unproven; what to check and how to undo:
  # docs/desktop-freeze.md. Matches the SSK portable SSD by its USB id.
  services.udev.extraRules = ''
    ACTION=="add|change", SUBSYSTEM=="scsi_disk", ATTRS{idVendor}=="090c", ATTRS{idProduct}=="2320", ATTR{manage_shutdown}="1"
  '';

  # ── Keep the root SSD's data fresh ─────────────────────
  # This SSD reads data that has sat for about a month many times more slowly
  # than fresh data, and writing the same bytes back restores the speed
  # (measured 2026-12-07 and 12-16, docs/desktop-freeze.md). Each boot reads
  # the system from such data: the dev services took 2-3 s each to start in
  # October and 20-35 s in mid-December. scripts/disk-refresh.py rewrites
  # every file older than three weeks in place; this runs it over the whole
  # disk, half an hour after a boot, at most once in six days. A pass that is
  # cut short (shutdown) is picked up after the next boot.
  #   start now:   sudo systemctl start --no-block disk-refresh
  #   follow it:   journalctl -fu disk-refresh
  #   stop it:     sudo systemctl stop disk-refresh   (safe at any moment)
  systemd.services.disk-refresh = {
    description = "Rewrite files older than three weeks so the root SSD reads them fast";
    path = [ pkgs.coreutils pkgs.util-linux config.nix.package ];
    restartIfChanged = false;   # a rebuild must not restart a pass that is under way
    serviceConfig = {
      Type = "oneshot";
      StateDirectory = "disk-refresh";
      # Own mount namespace: the script makes /nix/store writable for itself
      # alone, the way the Nix daemon does; everyone else keeps it read-only.
      PrivateMounts = true;
      # Disk reads give way to everyone else's. No CPU niceness: it needs
      # little CPU, and each file is held for an instant that must stay short.
      IOSchedulingClass = "idle";
      ExecStart = pkgs.writeShellScript "disk-refresh" ''
        set -eu
        refresh() { ${pkgs.python3}/bin/python3 -I ${../../scripts/disk-refresh.py} "$@"; }
        stamp=/var/lib/disk-refresh/complete
        if [ -e "$stamp" ] && [ $(( $(date +%s) - $(stat -c %Y "$stamp") )) -lt $(( 6 * 86400 )) ]; then
          echo "the last complete pass is less than six days old: nothing to do"
          exit 0
        fi
        mount -o remount,bind,rw /nix/store

        # Canary: rewrite one small package first and let Nix compare it with the
        # hash it has on record. Stops here if nothing could be written or if a
        # single byte differs, before anything else is touched.
        canary=${pkgs.hello}
        out=$(refresh --older-than 0 --quiet --immutable /nix/store "$canary")
        echo "canary $canary: $out"
        case "$out" in
          "0 files"*) echo "canary: nothing was rewritten, giving up"; exit 1 ;;
        esac
        check=$(nix-store --verify-path "$canary" 2>&1) || { echo "canary: $check"; exit 1; }
        case "$check" in
          *modified*|*error*) echo "canary: $check"; exit 1 ;;
        esac
        echo "canary: content still matches its hash"

        # The store first (programs and libraries: what a boot reads), then the rest
        # of the disk. Exit status 3 from a pass means it was stopped: no stamp then.
        refresh --duty 25 --immutable /nix/store /nix/store
        refresh --duty 25 --exclude /nix/store /
        touch "$stamp"
      '';
    };
  };
  systemd.timers.disk-refresh = {
    wantedBy = [ "timers.target" ];
    timerConfig.OnBootSec = "30min";
  };

  # ── What was the machine waiting for? ──────────────────
  # A line in the journal every 15 s while something is slow (waiting for CPU,
  # disk or memory, disk response times, the processes behind it), and one
  # every five minutes otherwise. Until 2026-12-16 every slow spell had to be
  # reconstructed afterwards from side effects; the freeze of that evening
  # left no trace at all. Read:  journalctl -t slow-probe --since 20:40
  systemd.services.slow-probe = {
    description = "Record what the machine waits for (CPU, disk, memory), every 15 s";
    wantedBy = [ "multi-user.target" ];
    serviceConfig = {
      ExecStart = "${pkgs.python3}/bin/python3 -I ${../../scripts/slow-probe.py}";
      SyslogIdentifier = "slow-probe";
      Restart = "always";
      RestartSec = 30;
      # root only to read every process's disk counters; it writes nothing
      ProtectSystem = "strict";
      ProtectHome = "read-only";
      PrivateNetwork = true;
      PrivateTmp = true;
      NoNewPrivileges = true;
      MemoryMax = "200M";
    };
  };

  # ── Intel Integrated Sensor Hub (ISH) — disabled ──────
  # ISHTP firmware times out every ~30s, wedging i915 IPC paths and
  # causing UI lag (esp. in Chrome's gpu-process). Sensors aren't used.
  boot.blacklistedKernelModules = [
    "intel_ishtp_hid"
    "intel_ishtp_loader"
    "intel_ish_ipc"
    "intel_ishtp"
    # xe: the other driver matching the GPU (8086:7d45). It refuses Meteor Lake
    # anyway, and keeping it out removes the i915/xe load race (see initrd below).
    "xe"
  ];

  # ── WiFi: force iwlwifi to load at boot ────────────────
  # The Meteor Lake CNVi wifi (Intel 8086:7e40) isn't always ready when
  # udev coldplugs, so its modalias auto-load event can be missed and the
  # interface never comes up (manual `modprobe iwlwifi` works fine — proof
  # it's a load-timing race, not firmware/hardware). Loading it explicitly
  # via systemd-modules-load makes it deterministic. Merges with kvm-intel
  # from hardware-configuration.nix.
  boot.kernelModules = [ "iwlwifi" ];

  # ── GPU: load i915 in the initrd ───────────────────────
  # 2026-09-30: a boot came up with no i915 at all — same modalias-race class
  # as iwlwifi above. The GPU's PCI id resolves to both i915 and xe; only xe
  # (which refuses Meteor Lake without force_probe) got loaded. X then started
  # on a dummy 800x600 "None-1" output with llvmpipe: unusable, hung-looking
  # session. Loading i915 from the initrd makes it deterministic (+ early KMS).
  # See docs/external-display.md for the symptoms.
  boot.initrd.kernelModules = [ "i915" ];

  # ── GPU / hardware acceleration (Intel Core Ultra / Xe) ─
  services.xserver.videoDrivers = [ "modesetting" ];
  hardware.graphics = {
    enable = true;
    extraPackages = with pkgs; [
      intel-media-driver  # iHD VA-API driver (Broadwell+, required for Meteor Lake)
    ];
  };
  environment.variables.LIBVA_DRIVER_NAME = "iHD";
  environment.systemPackages = with pkgs; [ libva-utils ];

  # SDDM wallpaper (modules/sddm-theme.nix): nixos-lightdark2. A plain copy of
  # home/dotfiles/wallpapers/nixos-lightdark2.png, because files there are Git
  # LFS and Nix must not read LFS pointers at build time.
  proasync.sddmBackground = ./sddm-background.png;

  # ── Bluetooth ──────────────────────────────────────────
  hardware.bluetooth = {
    enable = true;
    powerOnBoot = true;
  };
  services.blueman.enable = true;

  # ── Power management ───────────────────────────────────
  services.thermald.enable = true;          # Intel thermal daemon — prevents throttling/overheating
  services.power-profiles-daemon.enable = true;  # Balanced/performance/power-save switching

  # ── Lid switch — logind ignores it ────────────────────
  # niri turns eDP-1 off/on itself (switch-events in niri/config.kdl);
  # Awesome does nothing on lid close. Neither suspends.
  services.logind.settings.Login.HandleLidSwitch = "ignore";
  services.logind.settings.Login.HandleLidSwitchExternalPower = "ignore";
  services.logind.settings.Login.HandleLidSwitchDocked = "ignore";

  # ── SDDM HiDPI (2880x1800 display) ────────────────────
  # The greeter does not inherit display-manager's environment: SDDM builds it
  # from scratch (locale, library/QML paths, XDG_DATA_DIRS; Greeter.cpp) plus
  # General.GreeterEnvironment. A QT_SCALE_FACTOR on the service, as used
  # until 2026-10-12, never reached it, so the greeter ran at 1x on the 254-dpi
  # panel (9 pt = 12 px, unreadable). Scale only the panel; an external
  # monitor keeps 1x, where 1x is right.
  services.displayManager.sddm.settings = {
    General.EnableHiDPI = true;
    General.GreeterEnvironment = "QT_SCREEN_SCALE_FACTORS=eDP-1=2";
    Wayland.EnableHiDPI = true;
  };
  # Awesome is this laptop's desktop. SDDM remembers the last session by its
  # /nix/store path, which changes on updates; then it fell back to another
  # session (2026-10-09 it logged into niri). This makes the fallback Awesome.
  services.displayManager.defaultSession = "none+awesome";

  # ── X11 HiDPI (for Awesome WM on 2880x1800) ──────────
  # Xft.dpi 160 itself comes from home/home.nix xresources (merged by the
  # xrdb call in modules/common.nix sessionCommands).
  services.xserver.displayManager.sessionCommands = ''
    export QT_AUTO_SCREEN_SCALE_FACTOR=1
  '';

  system.stateVersion = "25.11";
}
