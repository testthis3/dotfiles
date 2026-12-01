#!/bin/sh

echo "========== SYSTEM =========="
uname -a
uptime
echo

echo "========== USER =========="
id
who
echo
echo "--- Recent logins ---"
last -a | head -20
echo

echo "========== PROCESSES =========="
ps aux --sort=-%cpu | head -25
echo

echo "========== NETWORK =========="
echo "--- Listening ports ---"
doas ss -lntup
echo
echo "--- Established connections ---"
doas ss -tunp state established
echo

echo "========== SERVICES =========="
doas sv status /var/service/*
echo

echo "========== SSH =========="
doas sv status sshd 2>&1
echo
doas ss -lntup | grep -E '(:22 |:22$)' || echo "No SSH listener found"
echo

echo "========== CRON =========="
echo "--- User crontab ---"
crontab -l 2>&1
echo
echo "--- System cron ---"
doas find /etc/cron* -maxdepth 2 -type f -ls 2>/dev/null
echo

echo "========== STARTUP =========="
echo "--- User startup files ---"
ls -la ~/.config/autostart 2>/dev/null
echo
ls -la ~/.config 2>/dev/null | head -50
echo
echo "--- X11 startup ---"
ls -l ~/.xinitrc 2>/dev/null
echo

echo "========== RECENT FILES =========="
echo "--- Recent files in /tmp ---"
find /tmp /var/tmp /dev/shm -type f -mtime -7 -ls 2>/dev/null
echo
echo "--- Recently modified executables in home ---"
find "$HOME" -type f -executable -mtime -7 -ls 2>/dev/null | head -100
echo

echo "========== AUTH LOG =========="
if [ -f /var/log/auth.log ]; then
    doas grep -Ei 'failed|failure|accepted|authentication|doas|login' \
        /var/log/auth.log | tail -100
else
    echo "/var/log/auth.log not found"
fi
echo

echo "========== SYSTEM LOG =========="
if [ -f /var/log/messages ]; then
    doas tail -100 /var/log/messages
else
    echo "/var/log/messages not found"
fi
echo

echo "========== SUID FILES =========="
doas find / -xdev -type f -perm -4000 -ls 2>/dev/null
echo

echo "========== DONE =========="
