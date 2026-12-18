#!/bin/sh

# Session identity
export XDG_CURRENT_DESKTOP=dwl
export XDG_SESSION_DESKTOP=dwl
export XDG_SESSION_TYPE=wayland

# KDE integration
export QT_QPA_PLATFORMTHEME=kde
export XDG_MENU_PREFIX=plasma-

# Start compositor
exec dwl -s "$HOME/.config/dwl/autostart.sh"
