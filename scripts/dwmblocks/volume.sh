#!/bin/bash

# Get volume and mute status 
volume=$(pamixer --get-volume)
is_muted=$(pamixer --get-mute)

# Check if muted 
if [ "$is_muted" = "true" ]; then
    printf "Muted | "
else 
    printf "Vol: %s%% | " "${volume}"
fi
