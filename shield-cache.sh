#!/usr/bin/env bash
# Free storage by clearing every app's cache.
#
#   ./shield-cache.sh           dry run - free space and the biggest caches
#   ./shield-cache.sh --apply   clear all app caches
#
# Only caches are cleared: settings, logins and app data stay. Apps rebuild their caches as
# they need them, so each app's next launch is a little slower. There is nothing to restore.
# A nearly full /data slows the SHIELD's flash storage down, so this helps beyond the space.
source "$(dirname "$0")/common.sh"
require_device

APPLY=0
case "${1:-}" in
  "") ;;
  --apply) APPLY=1 ;;
  *) die "usage: $0 [--apply]" ;;
esac

free_space() { ash df -h /data | tail -1 | awk '{print $4 " free of " $2 " (" $5 " used)"}'; }

# One item per line from a `Key: ["a","b",...]` line of dumpsys diskstats.
json_list() { sed -n "s/^$1: \[\(.*\)\]$/\1/p" | tr ',' '\n' | tr -d '"'; }

# Per-app sizes in `dumpsys diskstats` come from a job Android runs about once a day, only
# while idle. Run it now (AOSP's fixed job id for DiskStatsLoggingService) and wait for new
# numbers. Sets STATS to the diskstats output, and FRESH=1 if it was updated.
DISKSTATS_JOB=1145656139
STATS=""; FRESH=0
load_stats() {
  local before out _
  STATS=$(ash dumpsys diskstats)
  before=$(grep '^Cache Sizes' <<<"$STATS" || true)
  out=$(ash cmd jobscheduler run -f android "$DISKSTATS_JOB" 2>&1 || true)
  case "$out" in *"Running job"*) ;; *) return 0 ;; esac
  for _ in 1 2 3 4 5 6 7 8 9 10; do
    sleep 2
    STATS=$(ash dumpsys diskstats)
    [ "$(grep '^Cache Sizes' <<<"$STATS" || true)" = "$before" ] || { FRESH=1; return 0; }
  done
}

# "<bytes> <package>" per app from STATS, biggest cache first.
caches() {
  paste -d' ' <(json_list "Cache Sizes" <<<"$STATS") <(json_list "Package Names" <<<"$STATS") \
    | sort -rn
}

echo "Storage: $(free_space)"
[ "$APPLY" = 1 ] || echo "(dry run - add --apply to make changes)"

if [ "$APPLY" = 0 ]; then
  echo "Measuring app caches..."
  load_stats
  list=$(caches)
  if [ -n "$list" ]; then
    if [ "$FRESH" = 1 ]; then echo "Biggest app caches:"
    else echo "Biggest app caches (Android's last storage scan - it could not be refreshed, so may be out of date):"; fi
    awk 'NR <= 10 && $1 >= 5e5 { printf "  %7.0f MB  %s\n", $1 / 1e6, $2 }' <<<"$list"
    echo "  would clear all app caches: about $(awk '{ s += $1 } END { printf "%.0f", s / 1e6 }' <<<"$list") MB"
  else
    echo "  would clear all app caches (Android hasn't measured them yet)"
  fi
  echo "Re-run with --apply."
  exit 0
fi

ash pm trim-caches 999G   # asks Android to free up to 999G: it clears every app cache
echo "  cleared all app caches"
echo "Storage now: $(free_space)"
