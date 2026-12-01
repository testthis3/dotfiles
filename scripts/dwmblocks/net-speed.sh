#!/bin/sh

test="speedtest-cli --simple"

Ping=$($test | awk '/Ping/ {print $2" "$3}')
Down_sp=$($test | awk '/Download/ {print $2" "$3}')
Up_sp=$($test | awk '/Upload/ {print $2" "$3}')

echo "P: $Ping, D: $Down_sp, U: $Up_sp" 
