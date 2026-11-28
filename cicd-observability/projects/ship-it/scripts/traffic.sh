#!/usr/bin/env bash
# traffic.sh [SECONDS=90] [URL=http://localhost:8090]: be the customers, and SEE what a release does to them.
#
# Every 0.3 s one "customer" asks the shop who is serving (GET /api/info: version + Pod name) and then orders a chai
# (POST /order?item=chai). Every 3 seconds it prints one line:
#
#   18:02:09  chai-blue v1.0.2: 7   chai-green v1.0.3: 3   | ordered 10  failed 0
#
# so you can watch a release happen to real traffic: the version mix, and how many orders failed. At the end: a scoreboard.
# It only READS and orders chai: it changes nothing in the cluster. Needs: curl, awk. Ctrl+C stops early (the scoreboard still prints).
SECS=${1:-90}; URL=${2:-${TRAFFIC_URL:-http://localhost:8090}}
command -v curl >/dev/null 2>&1 || { echo "✖ curl is needed" >&2; exit 1; }
curl -s -m 3 -o /dev/null "$URL/healthz" || { echo "✖ nothing answers at $URL. Open the doors first: ./cicd-observability/scripts/forward.sh start   (production is port 8090)" >&2; exit 1; }
TMP=$(mktemp); trap 'rm -f "$TMP"' EXIT
echo "Customers are ordering at $URL for $SECS s (Ctrl+C to stop early). One line every 3 s:"
START=$(date +%s); LASTP=$START
summary() {  # summary FILE → prints the mix of "who served" and the totals
  awk -F'\t' '
    { total++; if ($2 != "200") bad++; if ($1 != "-") who[$1]++ }
    END {
      for (k in who) printf "%s: %d  ", k, who[k]
      printf "| ordered %d  failed %d\n", total, bad+0
    }' "$1" | sed 's/  |/   |/'
}
WINDOW=$(mktemp); trap 'rm -f "$TMP" "$WINDOW"' EXIT
finish() {
  echo; echo "──────── scoreboard ────────"
  if [ -s "$TMP" ]; then
    awk -F'\t' '{ total++; if ($2 != "200") bad++; if ($1 != "-") who[$1]++ }
      END {
        for (k in who) printf "  served by %-22s %5d  (%d%%)\n", k, who[k], who[k]*100/total
        printf "  orders: %d   failed: %d   (%.1f%% of customers saw an error)\n", total, bad+0, (bad+0)*100/total
        if (bad+0 == 0) print "  ✔ nobody noticed anything"; else printf "  ✖ about %.0f seconds of trouble (at 0.3 s per customer)\n", (bad+0)*0.3
      }' "$TMP"
  else echo "  (no customers were served)"; fi
  exit 0
}
trap finish INT
while [ $(( $(date +%s) - START )) -lt "$SECS" ]; do
  info=$(curl -s -m 2 "$URL/api/info" || true)
  ver=$(printf '%s' "$info" | sed -n 's/.*"version": "\([^"]*\)".*/\1/p'); host=$(printf '%s' "$info" | sed -n 's/.*"hostname": "\([^"]*\)".*/\1/p')
  who="-"; [ -z "$ver" ] || who="$(printf '%s' "$host" | sed -E 's/^(chai-[a-z]+)-.*/\1/;t;s/-[a-z0-9]{8,10}-[a-z0-9]{5}$//') v$ver"
  code=$(curl -s -m 3 -o /dev/null -w '%{http_code}' -X POST "$URL/order?item=chai" || echo 000)
  printf '%s\t%s\n' "$who" "$code" | tee -a "$WINDOW" >> "$TMP"
  now=$(date +%s)
  if [ $(( now - LASTP )) -ge 3 ]; then
    printf '%s  ' "$(date +%H:%M:%S)"; summary "$WINDOW"; : > "$WINDOW"; LASTP=$now
  fi
  sleep 0.3
done
finish
