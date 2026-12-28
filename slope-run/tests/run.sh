#!/bin/bash
# bash tests/run.sh OUTDIR "2,5,9" [weave|idle|expert] : plays by itself off screen, silent, saves screenshots and frame times.
G=${GODOT:-godot}
cd "$(dirname "$0")/.." && timeout ${LIMIT:-60} $G --path . --windowed --resolution ${SIZE:-1600x900} --position -6000,0 --audio-driver Dummy res://tests/shot.tscn -- out=$1 secs=$2 bot=${3:-weave} jump=${JUMP:-0} tag=$TAG $MORE 2>&1 | grep -vE "^$|Godot Engine|D3D12"
