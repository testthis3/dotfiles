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

    dwmblocks &
    exec dwm
'
