#!/bin/bash
# Start (idempotently) the key daemon, the LED renderer and the 9010 state listener.
PATH=/usr/bin:/bin:/usr/sbin:/sbin
BASE=/userdata/xiaozhi-keys
mkdir -p "$BASE"
[ -s "$BASE/state" ] || echo idle >"$BASE/state"
[ -s "$BASE/mic_muted" ] || echo 0 >"$BASE/mic_muted"

# The LVA bridge uses channel 0 of the 8-channel array. On this box that
# channel's ADC gain defaults to 0 after the stock speaker app is stopped,
# which makes the mic look silent. Keep it at 3 (the value the other groups
# use) so wake word detection survives reboots and mic-service restarts.
amixer -c 0 cset numid=12 3 >/dev/null 2>&1
amixer -c 0 cset numid=13 3 >/dev/null 2>&1

running() { ps | grep -v grep | grep -q "$1"; }

if ! running "$BASE/keysd.sh"; then
  setsid "$BASE/keysd.sh" >>"$BASE/keysd.out" 2>&1 &
fi
if ! running "$BASE/ledd.sh"; then
  setsid "$BASE/ledd.sh" >>"$BASE/ledd.out" 2>&1 &
fi
if ! netstat -lnt 2>/dev/null | grep -q ':9010 '; then
  setsid /usr/sbin/inetd "$BASE/inetd.conf" >>"$BASE/inetd.log" 2>&1 &
fi
sleep 0.3
ps | grep -v grep | grep -E "$BASE/(keysd|ledd).sh" | sed 's/^/running: /'
netstat -lnt 2>/dev/null | grep ':9010 ' || echo "warning: 9010 not listening"
