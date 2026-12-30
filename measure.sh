#!/bin/bash
# Shows how much GPU time the compositor uses with the workspace overview open and nothing
# moving. Run it once in each session and compare. Don't touch the mouse while it runs.
set -euo pipefail
pid=$(pgrep -u "$(id -u)" -x cosmic-comp | head -1) || { echo "cosmic-comp is not running" >&2; exit 1; }
gpu_ns() {
    # Files the compositor closes meanwhile make cat fail, which pipefail would report as no GPU data
    { cat /proc/"$pid"/fdinfo/* 2>/dev/null || true; } | awk '
        /^drm-client-id:/ { id = $2 }
        /^drm-engine-(gfx|render|compute):/ { t[id, $1] = $2; found = 1 }
        END { if (!found) exit 1; for (k in t) s += t[k]; printf "%.0f\n", s }'
}
cpu_ticks() { sed 's/.*) //' /proc/"$pid"/stat | awk '{ print $12 + $13 }'; }
gpu_ns >/dev/null || echo "note: this GPU driver doesn't report usage per process, only CPU is shown" >&2
echo "The overview opens in 3 seconds and is measured for 10. Hands off the mouse."
sleep 3
gdbus call --session --dest com.system76.CosmicWorkspaces \
    --object-path /com/system76/CosmicWorkspaces \
    --method com.system76.CosmicWorkspaces.Show >/dev/null \
    || { echo "The overview isn't running yet, try again in a moment." >&2; exit 1; }
sleep 3
g0=$(gpu_ns || echo 0); c0=$(cpu_ticks); t0=$(date +%s%N)
sleep 10
g1=$(gpu_ns || echo 0); c1=$(cpu_ticks); t1=$(date +%s%N)
case $(readlink /proc/"$pid"/exe 2>/dev/null || tr '\0' ' ' < /proc/"$pid"/cmdline) in
    /opt/cosmic-comp-patched/*) which=patched ;;
    *) which=original ;;
esac
awk -v w=$which -v g=$((g1 - g0)) -v c=$((c1 - c0)) -v hz="$(getconf CLK_TCK)" -v t=$((t1 - t0)) \
    'BEGIN { printf "%s cosmic-comp: GPU %.1f%%  CPU %.1f%% of one core\n", w, 100*g/t, 100*c/hz*1e9/t }' \
    | tee -a "$HOME/cosmic-patch-results.txt"
