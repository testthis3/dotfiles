#!/usr/bin/env bash
# wifitest.sh - compare two USB Wi-Fi adapters under the same conditions.
#
#   sudo ./wifitest.sh <iface>                 test one adapter (run once per adapter)
#   ./wifitest.sh compare <ifaceA> <ifaceB>    compare the saved results
#
# Optional environment variables:
#   COUNTRY=MA    regulatory domain to set        SCANS=5     scans per adapter
#   PINGS=100     pings in the link test          TARGET=ip   ping target (default: gateway)
#   IPERF=ip      iperf3 server for throughput    OUT=dir     results folder

set -u
OUT="${OUT:-./wifitest-results}"
COUNTRY="${COUNTRY:-MA}"
SCANS="${SCANS:-5}"
PINGS="${PINGS:-100}"
TARGET="${TARGET:-}"
IPERF="${IPERF:-}"
TAB=$'\t'

die() { echo "error: $*" >&2; exit 1; }
say() { echo "$@" | tee -a "$S"; }

# iw scan output -> BSSID <tab> MHz <tab> dBm <tab> SSID
parse_scan() {
  awk '
    /^BSS /       { m=$2; sub(/\(.*/, "", m); f=""; s="" }
    $1=="freq:"   { f=int($2) }
    $1=="signal:" { s=$2 }
    $1=="SSID:"   { ssid=$0; sub(/^[ \t]*SSID: ?/, "", ssid)
                    if (ssid=="") ssid="<hidden>"
                    if (m!="" && f!="" && s!="") printf "%s\t%s\t%s\t%s\n", m, f, s, ssid }
  '
}

band_stats() {
  awk -F'\t' '
    { if ($2<3000) { n24++; s24+=$3 } else { n5++; s5+=$3 }
      if (!n++ || $3>best) best=$3 }
    END { printf "  networks found : %d\n", n
          printf "  2.4GHz         : %d (avg %.1f dBm)\n", n24, n24 ? s24/n24 : 0
          printf "  5GHz           : %d (avg %.1f dBm)\n", n5,  n5  ? s5/n5   : 0
          printf "  strongest      : %s dBm\n", best }' "$1"
}

run_test() {
  local IF="$1"
  [ "$(id -u)" -eq 0 ] || die "run with sudo"
  [ -d "/sys/class/net/$IF" ] || die "interface '$IF' not found (see: ip link)"
  for c in iw awk sort ping; do command -v "$c" >/dev/null || die "missing command: $c"; done

  local D="$OUT/$IF"; mkdir -p "$D"
  S="$D/summary.txt"; : > "$S"

  say "== $IF  ($(date '+%F %T')) =="
  local drv usbid
  drv=$(basename "$(readlink -f "/sys/class/net/$IF/device/driver")" 2>/dev/null)
  usbid="$(cat "/sys/class/net/$IF/device/../idVendor" 2>/dev/null):$(cat "/sys/class/net/$IF/device/../idProduct" 2>/dev/null)"
  say "driver: $drv | USB id: $usbid | MAC: $(cat "/sys/class/net/$IF/address")"

  # --- setup ---
  iw reg set "$COUNTRY"
  ip link set "$IF" up
  iw dev "$IF" set power_save off 2>/dev/null
  sleep 2
  say "regulatory: $(iw reg get | grep -m1 country)"

  # --- scans ---
  say; say "-- scan test ($SCANS scans) --"
  : > "$D/scan_raw.tsv"
  local i try ok
  for i in $(seq 1 "$SCANS"); do
    ok=0
    for try in 1 2 3; do
      if iw dev "$IF" scan > "$D/scan_$i.txt" 2> "$D/scan_err.txt"; then ok=1; break; fi
      sleep 2
    done
    if [ "$ok" = 1 ]; then parse_scan < "$D/scan_$i.txt" >> "$D/scan_raw.tsv"
    else say "  scan $i failed: $(cat "$D/scan_err.txt")"; fi
    sleep 2
  done
  # keep the strongest reading per BSSID across all scans
  sort -t"$TAB" -k1,1 -k3,3nr "$D/scan_raw.tsv" | awk -F'\t' '!seen[$1]++' > "$D/scan_best.tsv"
  if [ -s "$D/scan_best.tsv" ]; then band_stats "$D/scan_best.tsv" | tee -a "$S"
  else say "  no networks found"; fi

  # --- link test (only if connected) ---
  say; say "-- link test --"
  if iw dev "$IF" link | grep -q '^Connected'; then
    iw dev "$IF" link | grep -E 'Connected|SSID|freq|signal|bitrate' | sed 's/^/  /' | tee -a "$S"
    local gw="$TARGET"
    [ -n "$gw" ] || gw=$(ip route show default dev "$IF" | awk '{print $3; exit}')
    if [ -n "$gw" ]; then
      say "  pinging $gw x$PINGS (about $((PINGS / 5))s)..."
      ping -I "$IF" -c "$PINGS" -i 0.2 -q "$gw" 2>&1 | grep -E 'packet loss|rtt' | sed 's/^/  /' | tee -a "$S"
    else
      say "  no gateway found on $IF; set TARGET=<ip> to ping something"
    fi
    iw dev "$IF" station dump | grep -E 'signal avg|tx bitrate|rx bitrate|tx retries|tx failed|beacon loss' | sed 's/^/  /' | tee -a "$S"
    if [ -n "$IPERF" ] && command -v iperf3 >/dev/null; then
      say "  iperf3 upload:";   iperf3 -c "$IPERF" -B "$(ip -4 -o addr show "$IF" | awk '{print $4}' | cut -d/ -f1)" -t 15 2>&1 | grep -E 'sender|receiver' | sed 's/^/    /' | tee -a "$S"
      say "  iperf3 download:"; iperf3 -c "$IPERF" -B "$(ip -4 -o addr show "$IF" | awk '{print $4}' | cut -d/ -f1)" -t 15 -R 2>&1 | grep -E 'sender|receiver' | sed 's/^/    /' | tee -a "$S"
    fi
  else
    say "  not connected: connect $IF to the SAME access point as the other adapter and re-run to include this part"
  fi

  # --- driver messages ---
  say; say "-- recent driver messages --"
  dmesg 2>/dev/null | grep -iE 'rtw|rtl88' | tail -n 8 | sed 's/^/  /' | tee -a "$S"
  [ "${PIPESTATUS[1]:-0}" = 0 ] || true

  say; say "Saved in $D/. Next: run this on the other adapter, then: $0 compare <ifaceA> <ifaceB>"
}

run_compare() {
  local A="$1" B="$2"
  local fa="$OUT/$A/scan_best.tsv" fb="$OUT/$B/scan_best.tsv"
  [ -s "$fa" ] || die "no scan results for $A (run: sudo $0 $A)"
  [ -s "$fb" ] || die "no scan results for $B (run: sudo $0 $B)"
  local tmp; tmp=$(mktemp -d)
  sort -t"$TAB" -k1,1 "$fa" > "$tmp/a"
  sort -t"$TAB" -k1,1 "$fb" > "$tmp/b"
  join -t"$TAB" -o 1.1,1.2,1.3,2.3,1.4 "$tmp/a" "$tmp/b" | sort -t"$TAB" -k2,2n -k3,3nr > "$tmp/common"
  local onlyA onlyB
  onlyA=$(join -t"$TAB" -v1 "$tmp/a" "$tmp/b" | wc -l)
  onlyB=$(join -t"$TAB" -v2 "$tmp/a" "$tmp/b" | wc -l)

  {
    echo "Signal in dBm (closer to 0 is stronger). diff = $A minus $B (positive: $A stronger)"
    echo
    printf "%-18s %5s %8s %8s %7s  %s\n" BSSID MHz "$A" "$B" diff SSID
    awk -F'\t' '{ printf "%-18s %5d %8.1f %8.1f %+7.1f  %s\n", $1,$2,$3,$4,$3-$4,$5 }' "$tmp/common"
    echo
    echo "Seen by both: $(wc -l < "$tmp/common") | only by $A: $onlyA | only by $B: $onlyB"
    echo
    awk -F'\t' -v A="$A" -v B="$B" '
      { band = ($2<3000) ? "2.4GHz" : "5GHz"; d = $3-$4
        n[band]++; sum[band]+=d; N++; SUM+=d
        if (d>2) wa[band]++; else if (d<-2) wb[band]++ }
      END {
        split("2.4GHz 5GHz", bands, " ")
        for (i=1; i<=2; i++) { x=bands[i]
          if (n[x]) printf "%-7s %3d common | avg diff %+5.1f dB | %s stronger on %d, %s stronger on %d\n", x, n[x], sum[x]/n[x], A, wa[x]+0, B, wb[x]+0 }
        if (!N) { print "No networks in common, scan again in the same spot."; exit }
        avg = SUM/N
        printf "\nOverall average difference: %+.1f dB\n", avg
        if      (avg >  3) printf "Verdict: %s receives clearly better.\n", A
        else if (avg < -3) printf "Verdict: %s receives clearly better.\n", B
        else               print  "Verdict: about the same signal; compare the link test and stability."
      }' "$tmp/common"
  } | tee "$OUT/compare_${A}_vs_${B}.txt"
  rm -rf "$tmp"
}

case "${1:-}" in
  ""|-h|--help) sed -n '2,11p' "$0" ;;
  compare)      [ $# -eq 3 ] || die "usage: $0 compare <ifaceA> <ifaceB>"; run_compare "$2" "$3" ;;
  *)            run_test "$1" ;;
esac
