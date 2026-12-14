#!/usr/bin/env bash

# Rofi power menu for the Wayland compositors (niri; Hyprland if it comes back)
# Single keypress: s=Shutdown, r=Reboot, l=Logout, k=Screens off, u=Suspend
# Or use arrow keys + Enter to select

# k: no password lock, by choice (removed 2026-12-14). niri turns the monitors
# off and any input wakes them. Hyprland is retired and keeps what it had, its
# own hyprlock: its config sets neither key_press_enables_dpms nor
# mouse_move_enables_dpms, so `dpms off` could leave the screens dark.
k_label="Screens off"
[ -n "${HYPRLAND_INSTANCE_SIGNATURE:-}" ] && k_label="Lock"

rofi -dmenu -i \
    -p "Power" \
    -theme ~/.config/rofi/powermenu.rasi \
    -kb-custom-1 "s" \
    -kb-custom-2 "r" \
    -kb-custom-3 "l" \
    -kb-custom-4 "k" \
    -kb-custom-5 "u" \
    <<< "$(printf "[s] Shutdown\n[r] Reboot\n[l] Logout\n[k] %s\n[u] Suspend" "$k_label")" \
    > /dev/null 2>&1

code=$?

case $code in
    10) systemctl poweroff ;;
    11) systemctl reboot ;;
    12) # Logout: this menu is shared by Hyprland and niri (Mod+X in both)
        if [ -n "${NIRI_SOCKET:-}" ]; then niri msg action quit --skip-confirmation
        else hyprctl dispatch exit; fi ;;
    13) # k, see the top of this file
        if [ -n "${HYPRLAND_INSTANCE_SIGNATURE:-}" ]; then hyprlock
        else niri msg action power-off-monitors; fi ;;
    14) systemctl suspend ;;
esac
