#!/bin/bash
G=${GODOT:-godot}
cd "$(dirname "$0")/.." && timeout $(( ${1:-60} + 40 )) $G --path . --windowed --resolution ${SIZE:-2560x1440} --position -6000,0 --audio-driver Dummy res://tests/soak.tscn -- secs=${1:-60} bot=${2:-expert} 2>&1 | grep -vE "^$|Godot Engine|D3D12"
