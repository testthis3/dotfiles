#!/bin/bash


usedspace=$(df -h / | awk 'NR==2' | awk '{print $3}' | sed 's/G//')
size=$(df -h / | awk 'NR==2' | awk '{print $2}' | sed 's/G//')

echo "${usedspace}/${size} | "
