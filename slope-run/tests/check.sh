#!/bin/bash
# bash tests/check.sh [seed] : geometry of many courses, about 40 seconds
G=${GODOT:-godot}
cd "$(dirname "$0")/.." && timeout 58 $G --path . --windowed --resolution 320x180 --position -6000,0 --audio-driver Dummy res://tests/check.tscn -- seed=${1:-1} 2>&1 | grep -vE "^$|Godot Engine|D3D12"
