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

# ALC (automatic level control) volumes ship at 24/12/14/14.  microWakeWord
# needs the full 31 to hear "okay nabu" at normal distance; openWakeWord is
# sensitive enough to work at the factory values, which makes the problem
# look like a wake-word-model issue instead of a gain issue.
for n in 32 33 34 35 36 37 38 39; do
  amixer -c 0 cset numid=$n 31 >/dev/null 2>&1
done

running() { ps | grep -v grep | grep -q "$1"; }

keysd_running() {
  [ -s "$BASE/keysd.pid" ] || return 1
  local pid
  pid=$(cat "$BASE/keysd.pid" 2>/dev/null)
  [ -n "$pid" ] && [ -d "/proc/$pid" ] || return 1
  tr '\0' ' ' <"/proc/$pid/cmdline" 2>/dev/null | grep -q "$BASE/keysd.sh"
}

if ! keysd_running; then
  # If the parent died, its event-reader children can survive and keep the
  # old FIFO/device open; kill only real script processes (BusyBox ps shows
  # them as "{keysd.sh}"), never the SSH command that invoked this script.
  for p in $(ps | grep '{keysd.sh}' | grep -v grep | awk '{print $1}'); do
    kill -9 "$p" 2>/dev/null
  done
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
