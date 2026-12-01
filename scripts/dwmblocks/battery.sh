#!/bin/sh
BATTERY="BAT1"
CAPACITY="/sys/class/power_supply/$BATTERY/capacity"
STATUS="/sys/class/power_supply/$BATTERY/status"

# Exit if no battery
[ ! -e "$CAPACITY" ] && echo "N/A" && exit

CAP=$(cat "$CAPACITY")
STAT=$(cat "$STATUS")

# Icons
if [ "$STAT" = "Charging" ]; then
    ICON="⚡"
else
    ICON="BAT"
fi

printf "%s %s%% | " "$ICON" "$CAP"
