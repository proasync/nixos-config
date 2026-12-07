{ config, pkgs, lib, ... }:

{
  imports = [ ./sddm-theme.nix ./somewm.nix ];

  # Allow unfree packages
  nixpkgs.config.allowUnfree = true;

  # Enable flakes
  nix.settings.experimental-features = [ "nix-command" "flakes" ];

  # ── Nix store hygiene ──────────────────────────────────
  nix.gc = {
    automatic = true;
    dates = "weekly";
    options = "--delete-older-than 30d";
  };
  # The weekly timer is persistent: a machine that was off on Monday 00:00 runs
  # the collection at its next boot, in the middle of login. It commits to the
  # Nix database once per deleted path (15,000 on 2026-12-07), which froze the
  # laptop's desktop for 11 minutes when its USB SSD was in a slow phase
  # (docs/desktop-freeze.md). So hold it back 20 minutes after it is triggered.
  # A collection by hand does not wait: sudo nix-collect-garbage --delete-older-than 30d
  systemd.services.nix-gc.serviceConfig.ExecStartPre = "${pkgs.coreutils}/bin/sleep 20m";
  nix.settings.auto-optimise-store = true;  # hard-link identical files

  # ── Bootloader ─────────────────────────────────────────
  boot.loader.systemd-boot.enable = true;
  boot.loader.efi.canTouchEfiVariables = true;
  # Cap boot entries so a small installer-made ESP can never fill up.
  boot.loader.systemd-boot.configurationLimit = 20;

  # ── Networking ─────────────────────────────────────────
  # (hostname = the host's name in flake.nix; mkHost sets it)
  networking.networkmanager.enable = true;

  # ── Timezone & locale ──────────────────────────────────
  time.timeZone = "Europe/Stockholm";
  i18n.defaultLocale = "en_US.UTF-8";
  i18n.extraLocaleSettings = {
    LC_ADDRESS = "sv_SE.UTF-8";
    LC_IDENTIFICATION = "sv_SE.UTF-8";
    LC_MEASUREMENT = "sv_SE.UTF-8";
    LC_MONETARY = "sv_SE.UTF-8";
    LC_NAME = "sv_SE.UTF-8";
    LC_NUMERIC = "sv_SE.UTF-8";
    LC_PAPER = "sv_SE.UTF-8";
    LC_TELEPHONE = "sv_SE.UTF-8";
    LC_TIME = "sv_SE.UTF-8";
  };

  # ── Keyboard layout (X11) ──────────────────────────────
  services.xserver.xkb = {
    layout = "us";
    variant = "";
  };

  # ── User account ───────────────────────────────────────
  users.users.proasync = {
    isNormalUser = true;
    description = "Proasync";
    extraGroups = [ "networkmanager" "wheel" "docker" "lp" ];
  };

  # ── Display / Window Managers ──────────────────────────
  services.xserver.enable = true;
  services.xserver.windowManager.awesome.enable = true;
  programs.niri.enable = true;
  # Hyprland is retired but kept: modules/hyprland.nix, imported by no host.

  # ── Screen lock for Awesome (X11), on request only ────
  # i3lock-color (themed in home/dotfiles/awesome/scripts/lock.sh) plus its PAM
  # service. xss-lock is started by Awesome's rc.lua, not by
  # programs.xss-lock: that one is a graphical-session.target service, and
  # SomeWM and niri start that target too, so it would run there as well.
  # Wayland sessions lock with swaylock (wm-scripts/lock.sh).
  programs.i3lock = {
    enable = true;
    package = pkgs.i3lock-color;
  };
  # (xss-lock itself is in environment.systemPackages below)

  # ── SDDM ──────────────────────────────────────────────
  services.displayManager.sddm.enable = true;
  services.displayManager.sddm.theme = "catppuccin-sddm-corners";
  services.displayManager.sddm.package = pkgs.kdePackages.sddm;
  services.displayManager.sddm.extraPackages = with pkgs.qt6; [
    qt5compat
    qtwayland
    qtquick3d
    qtsvg
  ];
  services.libinput.enable = true;

  # ── USB auto-mount ───────────────────────────────────
  services.udisks2.enable = true;

  # ── File manager (Thunar) ──────────────────────────────
  # Installed the NixOS way instead of as plain user packages: the module
  # registers Thunar's D-Bus/systemd units and enables xfconf (its settings
  # store); gvfs = trash and network/phone mounts, tumbler = thumbnails. As user
  # packages, a cold Thunar took ~26 s to answer, so Chrome's "Show in folder"
  # (portal → FileManager1) timed out at 25 s and fell back to the folder
  # handler (2026-10-15).
  programs.thunar = {
    enable = true;
    plugins = with pkgs; [ thunar-archive-plugin thunar-volman ];
  };
  services.gvfs.enable = true;
  services.tumbler.enable = true;
  # Start Thunar's daemon with the desktop session, so "Show in folder" never
  # waits for a cold start. partOf stops it at logout: the next login may be a
  # different WM/display and must get a fresh one.
  # enableDefaultPath = false: merely declaring the unit here makes NixOS give
  # it a PATH of only coreutils/findutils/grep/sed/systemd. Thunar (GLib) hides
  # every app whose Exec/TryExec it cannot find on PATH, so mpv, imv and most
  # others were missing and a double-click asked "Open with" (2026-12-01).
  # Without the override the daemon inherits the session's PATH.
  systemd.user.services.thunar = {
    enableDefaultPath = false;
    wantedBy = [ "graphical-session.target" ];
    partOf = [ "graphical-session.target" ];
    after = [ "graphical-session.target" ];
  };

  # ── Audio (PipeWire) ──────────────────────────────────
  # Handles Bluetooth audio (A2DP hi-fi + HSP/HFP mic auto-switch) out of the box.
  services.pipewire = {
    enable = true;
    alsa.enable = true;
    alsa.support32Bit = true;
    pulse.enable = true;        # PulseAudio compat — provides pactl/paplay
    wireplumber.enable = true;
  };
  security.rtkit.enable = true; # realtime scheduling for low audio latency

  # ── X11 Session Commands ───────────────────────────────
  services.xserver.displayManager.sessionCommands = ''
    export GNOME_KEYRING_CONTROL=/run/user/$UID/keyring
    export SSH_AUTH_SOCK=/run/user/$UID/gcr/ssh
    export GTK_THEME=catppuccin-mocha-mauve-standard
    export XCURSOR_THEME=Bibata-Modern-Ice
    export XCURSOR_SIZE=24
    systemctl --user import-environment GNOME_KEYRING_CONTROL SSH_AUTH_SOCK GTK_THEME XCURSOR_THEME XCURSOR_SIZE XCURSOR_PATH
    # A Wayland session (SomeWM, niri) that ended without cleaning up leaves its
    # variables in the systemd user manager if that outlived it (SSH, tmux).
    # Portals would then pick that desktop's backends in this X11 session. An X11
    # login normally has none of these there, so this changes nothing otherwise.
    systemctl --user unset-environment WAYLAND_DISPLAY XDG_CURRENT_DESKTOP XDG_SESSION_TYPE NIXOS_OZONE_WL
    systemctl --user try-restart xdg-desktop-portal.service
    ${pkgs.xrdb}/bin/xrdb -merge $HOME/.Xresources
    ${pkgs.xsetroot}/bin/xsetroot -cursor_name left_ptr
  '';

  # ── System-level packages (shared across all hosts) ────
  environment.systemPackages = with pkgs; [
    git
    curl
    openssh
    acl
    psmisc
    adwaita-icon-theme
    bibata-cursors
    libsecret
    usbutils
    xss-lock   # X11 lock trigger, started by Awesome's rc.lua (see "Screen lock" above)
  ];

  # ── Fonts (registered with fontconfig for all users + SDDM) ──
  fonts.packages = with pkgs; [
    nerd-fonts.mononoki   # terminal / bar / awesome theme glyphs
    font-awesome          # waybar icons
  ];

  # ── Cursor theme ───────────────────────────────────────
  xdg.icons.fallbackCursorThemes = [ "Bibata-Modern-Ice" ];
  environment.variables = {
    XCURSOR_THEME = "Bibata-Modern-Ice";
    XCURSOR_SIZE = "24";
  };

  # ── Keyboard remapping (CapsLock → Fn, Fn+HJKL = arrows) ──
  services.keyd = {
    enable = true;
    keyboards.default = {
      ids = [ "*" ];
      settings = {
        main.capslock = "layer(nav)";
        nav = {
          h = "left";
          j = "down";
          k = "up";
          l = "right";
          "1" = "f1";
          "2" = "f2";
          "3" = "f3";
          "4" = "f4";
          "5" = "f5";
          "6" = "f6";
          "7" = "f7";
          "8" = "f8";
          "9" = "f9";
        };
      };
    };
  };

  # ── AppImage support (FUSE2) ───────────────────────────
  programs.appimage = {
    enable = true;
    binfmt = true;   # run AppImages directly without appimage-run wrapper
  };

  # ── Printing (CUPS) ────────────────────────────────────
  services.printing = {
    enable = true;
    drivers = with pkgs; [ gutenprint hplip ];
  };
  services.avahi = {
    enable = true;
    nssmdns4 = true;
    openFirewall = true;
  };

  # ── Docker ─────────────────────────────────────────────
  virtualisation.docker.enable = true;

  # ── Memory: compressed swap in RAM + early OOM killer ──
  # With no swap, running out of RAM froze the laptop solid (2026-10-08, see
  # docs/desktop-freeze.md): the kernel thrashes long before its own OOM
  # killer acts. zram = swap on a compressed RAM disk — no partition, nothing
  # written to the SSD. Idle pages compress ~3:1, so 30 GB acts like ~40 GB.
  zramSwap.enable = true;   # zstd, holds up to 50 % of RAM (uncompressed)
  # When RAM *and* swap are both under 10 % free, earlyoom kills the process
  # holding the most RAM (--sort-by-rss), logs it (journalctl -u earlyoom) and
  # shows a desktop notification. Its default, the kernel's OOM score, went
  # wrong on 2026-11-25: Chrome/VS Code renderers (oom_score_adj 300) and tray
  # applets (200) outrank any multi-GB process with 0, so it closed 20 small
  # things and freed nothing. --ignore keeps the desktop itself out of the
  # choice (names as in /proc/PID/comm; `.?` covers NixOS wrappers like
  # ".awesome-wrappe"; no backslashes because the args pass through a systemd
  # Environment= line). Not --avoid: with --sort-by-rss it subtracts 3 GiB from
  # the size, and a negative size falls back to comparing OOM scores.
  services.earlyoom = {
    enable = true;
    enableNotifications = true;
    extraArgs = [
      "--sort-by-rss"
      "--ignore"
      "^(X|Xorg|.?awesome.*|picom|.?[Hh]yprland.*|niri|sddm.*|systemd.*|keyd|pipewire.*|wireplumber|dbus-.*)$"
    ];
  };

  # ── Desktop services ───────────────────────────────────
  services.dbus.enable = true;
  services.gnome.gnome-keyring.enable = true;
  security.pam.services.sddm.enableGnomeKeyring = true;
  security.pam.services.login.enableGnomeKeyring = true;
  programs.dconf.enable = true;
  # nix-ld lets prebuilt dynamic binaries (npm-downloaded Electron, esbuild,
  # prebuild-install artifacts like better-sqlite3, …) run unpatched.
  programs.nix-ld.enable = true;
  programs.nix-ld.libraries = with pkgs; [
    # Electron / Chromium runtime dependencies
    # (pagoda-monorepo apps/printing-service runs Electron 33 from node_modules)
    glib
    gtk3
    nss
    nspr
    dbus
    atk
    at-spi2-atk
    at-spi2-core
    cups
    libdrm
    pango
    cairo
    libx11
    libxcomposite
    libxdamage
    libxext
    libxfixes
    libxrandr
    mesa
    libgbm
    expat
    libxcb
    libxkbcommon
    alsa-lib
    gdk-pixbuf
    systemd
    libGL
    libxscrnsaver
    libxtst
    libxcursor
    libxi
    libxrender
    libxshmfence
    # generic native-module runtime deps (lightningcss & co. need libstdc++)
    stdenv.cc.cc.lib
    zlib
    fontconfig
    freetype
    wayland
  ];
  security.polkit.enable = true;
}
