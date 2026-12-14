#!/bin/sh

exec dbus-run-session -- sh -c '
    xrdb .config/Xdefaults
    
    sxhkd &
    dunst &
    mpd &
    jellyfin-mpv-shim &
    playerctld daemon &
    
    screentime &
    battery-notifier.sh &

    setxkbmap -layout us,ara,fr -option "grp:ctrl_space_toggle"
    setxkbmap -option caps:escape
    xinput set-prop "ELAN0709:00 04F3:30A0 Touchpad" "Synaptics Tap Action" 1 3 0 0 1 3 0


    dwmblocks &
    exec dwm
'
