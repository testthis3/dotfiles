#INTERFACE=$(iw dev | awk '$1=="Interface"{print $2}')

# No wireless interface
#[ -z "$INTERFACE" ] && echo "No WiFi" && exit 0

# LINK=$(iw dev "$INTERFACE" link)
INTERFACE="wlo1"
SSID=$(iwgetid -r "$INTERFACE")


IP=$(ip -4 -o addr show "$INTERFACE" | awk '{print $4}' | cut -d/ -f1)

# Disconnected
# echo "$LINK" | grep -q "Not connected" && echo "Disconnected" && exit
[ -z "$SSID" ] && echo "Disconnected | " && exit 0

# Connected
# SSID=$(echo "$LINK" | grep SSID | cut -d' ' -f2-)

# Fetch today's total data usage from vnstat (combining Rx and Tx)
# DATA=$(vnstat -i "$INTERFACE" -d --oneline | cut -d';' -f11)
DATA=$(vnstat -i "$INTERFACE" | grep today | cut -d'|' -f3 | sed 's/^[[:space:]]*//')

#echo "$IP - $SSID: $DATA | "
echo "$SSID | "
