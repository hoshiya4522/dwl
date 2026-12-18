#!/bin/sh

# D-Bus and systemd integration
dbus-update-activation-environment --systemd \
    WAYLAND_DISPLAY \
    XDG_CURRENT_DESKTOP \
    XDG_SESSION_DESKTOP \
    XDG_SESSION_TYPE \
    QT_QPA_PLATFORMTHEME \
    XDG_MENU_PREFIX

# KDE services
systemctl --user reset-failed \
    plasma-xdg-desktop-portal-kde.service

# Initialize and unlock KWallet
/usr/libexec/pam_kwallet_init

# Wallpaper
swaybg -i "$HOME/Pictures/Wallpapers/nasa_space.jpg" &

# Desktop shell
qs &

wait
