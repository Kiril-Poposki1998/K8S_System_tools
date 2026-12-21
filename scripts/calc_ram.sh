#!/usr/bin/env bash

kubectl top pod -A | awk '{print $4}' | grep "^[1-9]" | sed "s/Mi//g" > /tmp/ram.txt
awk '{s+=$1} END {printf "%.0f\n", s}' /tmp/ram.txt
rm /tmp/ram.txt
