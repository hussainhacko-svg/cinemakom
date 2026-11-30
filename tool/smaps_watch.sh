#!/bin/bash
# Snapshots a running memory test's /proc/<pid>/smaps at every sample its
# log prints ("memory 63s closed #1: ..."), for tool/smaps_group.py
# (docs/MEMORY.md §4.4: which kind of memory grew).
#
#   tool/smaps_watch.sh <test log> <out dir> <process pattern>
#   e.g. tool/smaps_watch.sh build/memory/run.log build/memory/smaps 'bundle/cinemakom'
#
# Start it before the test writes its first sample; it stops once the test
# passes or fails.
log=${1:?log}; out=${2:?out dir}; pattern=${3:?process pattern}
mkdir -p "$out"
tail -n 0 -F "$log" 2>/dev/null | while IFS= read -r line; do
  if [[ $line =~ memory\ ([0-9]+)s\ ([^:]+): ]]; then
    pid=$(pgrep -f "$pattern" | head -1)
    [ -n "$pid" ] || continue
    label=$(echo "${BASH_REMATCH[2]}" | tr -c 'A-Za-z0-9#' '_')
    cp /proc/$pid/smaps "$out/${BASH_REMATCH[1]}s_$label.smaps" 2>/dev/null
    echo "snap ${BASH_REMATCH[1]}s $label"
  fi
  [[ $line == *"All tests passed"* || $line == *"Some tests failed"* ]] && exit 0
done
