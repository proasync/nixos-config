{ symlinkJoin, makeWrapper, postman, gsettings-desktop-schemas, gtk3 }:

# Postman with two fixes to how it starts. The app-menu entry and postman://
# links (the browser sign-in hands back to the app through them) run plain
# `postman`, so they get this wrapper too.
#
# - Under Wayland (SomeWM, niri) its window was garbled: horizontal stripes of
#   smeared text, seen on work-desktop on 2026-12-17 (two AMD GPUs: the RX 460/560
#   drives the monitors, plus the 5600G's own). Postman 12.20 bundles Electron 37
#   (Chromium 138), older than the Chrome that runs fine here, and the compositor
#   misreads the GPU buffers it hands over. --disable-gpu-compositing hands over
#   plain shared-memory buffers instead and keeps GPU rendering, so it stays a
#   sharp native Wayland window (XWayland also renders fine, but blurs on the
#   laptop's 1.67x panel). Only added under Wayland: X11 (Awesome) is unaffected.
#   Try dropping it when nixpkgs moves Postman to a newer Electron.
# - Without GTK's GSettings schemas it logs "GLib-GIO-CRITICAL ...
#   g_settings_schema_source_lookup" when started from a terminal, and a GTK file
#   dialog (import/export) can abort. They are added the way nixpkgs' VS Code
#   adds them.
#
# Known, harmless: its built-in updater downloads a newer version into the
# read-only Nix store and fails with EROFS. Updates come with `nix flake update`.
symlinkJoin {
  name = "postman-${postman.version}";
  paths = [ postman ];
  nativeBuildInputs = [ makeWrapper ];
  postBuild = ''
    wrapProgram $out/bin/postman \
      --add-flags "\''${WAYLAND_DISPLAY:+--disable-gpu-compositing}" \
      --prefix XDG_DATA_DIRS : "${gsettings-desktop-schemas}/share/gsettings-schemas/${gsettings-desktop-schemas.name}:${gtk3}/share/gsettings-schemas/${gtk3.name}"
  '';
  inherit (postman) meta;
}
