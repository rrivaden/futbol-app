# shellcheck shell=bash
# Live stream stop check of sync-e2e (task 9.33). The iOS_Companion logs every received
# Live_Status at PhoneSync.dispatch ("Futbol.Live rx seq=<n>", before LiveClient filters it) and
# "Futbol.Live closed" when the live screen goes away (LiveClient.stop sends close). After the
# live pair, apple.sh collects those lines with `log show` from the phone simulator; this checks
# that the last rx line is at most LIVE_STOP_S seconds after the last closed line.
# bash 3.2 and the BWK awk of macOS: no mktime, no {n} intervals.
LIVE_STOP_S="${LIVE_STOP_S:-30}"

# live_stop_eval <log file>: prints one line ("pass ..." or "FAIL ...") and returns 0 or 1.
# Lines start with "YYYY-MM-DD HH:MM:SS[.frac][tz]" (log show default style); all lines of one
# file have the same time zone, so a day number plus seconds of the day is enough.
live_stop_eval() {
  [ -f "$1" ] || { echo "FAIL (no log file $1)"; return 1; }
  awk -v lim="$LIVE_STOP_S" '
    function secs(d, t,   a, b, y, m, dd, era, yoe, doy, doe) {
      split(d, a, "-"); split(substr(t, 1, 8), b, ":")
      y = a[1] + 0; m = a[2] + 0; dd = a[3] + 0
      if (m <= 2) y -= 1
      era = int(y / 400); yoe = y - era * 400
      doy = int((153 * (m > 2 ? m - 3 : m + 9) + 2) / 5) + dd - 1
      doe = yoe * 365 + int(yoe / 4) - int(yoe / 100) + doy
      return (era * 146097 + doe) * 86400 + b[1] * 3600 + b[2] * 60 + b[3]
    }
    $1 !~ /^[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]$/ { next }
    index($0, "Futbol.Live closed") { closed = secs($1, $2); ct = $2; nc++; next }
    index($0, "Futbol.Live rx ") {
      rx = secs($1, $2); rt = $2; nr++
      s = $0; sub(/.*Futbol\.Live rx /, "", s); rs = s
      if (nc) after++
      next
    }
    END {
      if (!nc) { printf "FAIL (no \"Futbol.Live closed\" line; %d rx line(s))\n", nr; exit 1 }
      if (!nr) { printf "FAIL (no \"Futbol.Live rx\" line; %d closed line(s))\n", nc; exit 1 }
      d = rx - closed
      msg = sprintf("last rx %s at %s, last closed at %s, %+ds (limit %ds), %d rx line(s), %d after the first closed", rs, substr(rt, 1, 8), substr(ct, 1, 8), d, lim, nr, after + 0)
      if (d <= lim) { print "pass (" msg ")"; exit 0 }
      print "FAIL (" msg ")"; exit 1
    }' "$1"
}
