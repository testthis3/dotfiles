#!/bin/bash

Ram=$(free -h | awk '/^Mem/ {print $3}' | sed s/i//g)
disk=$(df -h / | awk 'NR==2' | awk '{print $4}')
CPU=$(mpstat 1 1 | awk '/Average:/ && $2 == "all" {printf "%.0f%%", 100-$NF}')

echo "Avail: $disk | CPU: $CPU | R: $Ram | "

