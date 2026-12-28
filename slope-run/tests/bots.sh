#!/bin/bash
# bash tests/bots.sh OUTDIR : one bot per kind of obstacle and four on the real course, all at once, about 40 seconds
G=${GODOT:-godot}
cd "$(dirname "$0")/.."; O=$1; shift; rm -f $O/bot_*.log
for p in ${ONLY-blocks thin tilt sides steps leap pipe five redtube snake fork pistons movers slalom zigzag tunnel}; do
  timeout 50 $G --headless --path . res://tests/bot.tscn -- seed=1 runs=${RUNS:-4} parts=${PARTS:-45} only=$p "$@" > $O/bot_$p.log 2>&1 &
done
for s in ${SEEDS-1 101 201 301}; do timeout 50 $G --headless --path . res://tests/bot.tscn -- seed=$s runs=${RUNS:-4} parts=70 "$@" > $O/bot_all_$s.log 2>&1 & done
wait
for f in $O/bot_*.log; do printf "%-12s" "$(basename $f .log | sed s/bot_//)"; grep -hE "^BOT|^CONT" $f | sed 's/^BOT //' | tr '\n' ' '; grep -cE "SCRIPT ERROR" $f | sed 's/^0$//'; [ -n "$SHOW" ] && grep -hE "seed|no way|SCRIPT|at:.*res:" $f | sort | uniq -c | sort -rn | head -$SHOW; done
