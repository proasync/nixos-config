# Updating NixOS (all hosts)

How to update without the surprises of 2026-10-09, and what to check afterwards.

## Why that update hurt

The lock had not moved for 8 months (2026-02-13 → 2026-10-08 on `nixos-unstable`),
so everything changed at once. Nix caught the config-level breakage at build time
(nitrogen removed, swww renamed, renamed options). What it cannot catch is apps
*behaving* differently, and those were most of the pain:

| Change | Symptom | Fix (in repo unless noted) |
| --- | --- | --- |
| D-Bus implementation → dbus-broker | `nrs` stops right after building, nothing switches | `nrb` + reboot (switch inhibitor) |
| SDDM remembers the last session by `/nix/store` path | logged into niri instead of Awesome (laptop), and instead of SomeWM (work-desktop, again on 2026-12-14). niri's NixOS module makes itself the default | `services.displayManager.defaultSession`: laptop `"none+awesome"`, work-desktop `"somewm"`. home-desktop still defaults to niri |
| niri `disabled-on-external-mouse` + keyd virtual pointer | touchpad dead in niri | option removed in `niri/config.kdl` |
| niri needs `xwayland-satellite` on PATH | X11 apps don't start in niri | package added |
| Hyprland 0.56 removed `dwindle:pseudotile` | config error; Hyprland (UWSM) froze | option removed |
| Flameshot 14 captures via xdg-desktop-portal | "Unable to capture screen" in Awesome | HM activation sets `useX11LegacyScreenshot=true` |
| VS Code 1.140 draws its own frame (`_GTK_FRAME_EXTENTS`) | odd double border, no visible top gap | VS Code setting `window.titleBarStyle: native` (not in repo) |
| catppuccin-gtk 1.0.3 renamed the theme dir (no `+default`) | GTK apps light, white VS Code menu | theme name updated in `gtk.theme` + all `GTK_THEME` exports |
| nixpkgs dropped `nodejs_20` (upstream EOL) | `cd ~/dev/proasync-monorepo` → direnv "Node.js 20 support was removed" | that repo's `shell.nix` pins Node 20 from an older nixpkgs (like pagoda does for Node 18) |
| VS Code 1.140 ships Copilot built in | slow startup, extension host stalls | VS Code setting `chat.disableAIFeatures: true` (not in repo) |

## How to avoid it

1. **Update little and often.** Every 2–4 weeks on unstable means a handful of
   changes per update, each easy to spot. Months of drift means dozens at once.
2. **Or follow a stable release** (decision pending, not set up yet): pin
   `nixpkgs` to `nixos-YY.MM` and home-manager to `release-YY.MM`. Routine updates
   then only bring fixes; the big changes come twice a year, on a day you pick, with
   release notes to read first. Apps you want fresh (claude-code, VS Code) can come
   from an extra `nixpkgs-unstable` input. 26.11 is due around end of November 2026.
3. **Do it on a branch, on one machine first**, and only merge/push after a
   reboot into the new system worked. Other hosts follow with `git pull` + rebuild.
   First also `git -C ~/dev/proasync-monorepo pull` (on `develop`): the `pswarm` flake
   input reads that local checkout, so a rebuild fails if it lacks the commit
   `flake.lock` pins (see docs/install.md, open issue).

## Procedure

```sh
cd ~/nixos-config && git switch -c update/$(date +%Y-%m)
nix flake update
# every host must evaluate — fix warnings too, they become errors later
for h in proasync-laptop home-desktop work-desktop; do
  nix eval --raw .#nixosConfigurations.$h.config.system.build.toplevel.drvPath >/dev/null && echo "$h ok"
done
new=$(nix build --no-link --print-out-paths .#nixosConfigurations.$(hostname).config.system.build.toplevel)
nix store diff-closures /run/current-system "$new" | less   # what changes, by version
diff /run/current-system/switch-inhibitors "$new/switch-inhibitors"  # any output → reboot needed
```

Then save your work and either `nrs` (no inhibitor change) or `nrb` + reboot.
Databases are pinned to a major version (`postgresql_17`, `mariadb_114`), so an
update never migrates their data; bump those deliberately.

## After the reboot — checklist (laptop)

- Login screen preselects **Awesome** (on work-desktop: **SomeWM**); touchpad and keyboard work.
- Wallpaper is set (feh, `~/.fehbg`); picom runs and logs to `~/.cache/picom/`.
- **Super+P** screenshot works (Flameshot).
- **Super+X, k** turns every screen black, and any key brings the desktop back; nothing asks for a password. Nothing locks by itself: `pgrep xss-lock` prints nothing.
- VS Code and the Claude panel open normally.
- Dev shells still evaluate: `cd` into `~/dev/pagoda-monorepo` and `~/dev/proasync-monorepo`
  (direnv must not print "Falling back to previous environment"). Repos that take Node
  from the system nixpkgs break when nixpkgs drops an EOL Node; pin it in their `shell.nix`.
- `systemctl --failed` shows nothing new (`app-picom@autostart` always fails — harmless).
- `nixos-version` shows the new date; `claude --version` moved.
- Login was not stalled by desktop portals: `journalctl -b | grep -c "Timeout was reached"`
  should be 0. Before the 2026-10-09 update every Awesome login hit four 25 s D-Bus
  timeouts, three of them xdg-desktop-portal trying Hyprland's portal backend, which
  cannot run in X11. That was most of the "30 s until usable" after login.
  xdg-desktop-portal 1.22 no longer falls back to arbitrary backends: with no
  `XDG_CURRENT_DESKTOP` (an Awesome login) it uses gtk only, so xdg-desktop-portal-wlr
  (added for SomeWM) is never started there. Still check this after a portal change or
  an xdg-desktop-portal update.
- PostgreSQL warns "collation version mismatch" after a glibc bump (2.42 → 2.44 in that
  update). Rebuild the indexes, then record the new version:
  `sudo -u postgres psql -d <db> -c 'REINDEX DATABASE "<db>";' -c 'ALTER DATABASE "<db>" REFRESH COLLATION VERSION;'`
  for each database (`psql -l`), including `template1`.
- `nix flake update` also moves `somewm` (its `release/1.4` branch). To update only
  nixpkgs, `nix flake update nixpkgs home-manager`. Moving SomeWM to 2.x is not a plain
  update: follow [somewm-2.1.md](somewm-2.1.md).

If something is badly off: reboot and pick the previous generation in the boot
menu, then `git switch master` and investigate calmly.

## Settings that live outside this repo

Not managed by Nix, so they don't follow you to other machines:
`~/.config/Code/User/settings.json` (`window.titleBarStyle`, `chat.disableAIFeatures`,
`github.copilot.chat.claudeAgent.enabled`) and VS Code extensions.
