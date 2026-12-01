#!/bin/bash
# Xiaozhi speaker LED renderer (GPIO on/off only; no hardware PWM).
#   idle         -> green heartbeat (two short pulses, ~2.7s)
#   wake         -> blue solid
#   listening    -> blue slow blink (1s on / 0.6s off)
#   thinking     -> blue fast blink (0.12s)
#   speaking     -> green 1Hz blink (0.45s on/off)
#   muted        -> amber solid
#   disconnected -> red slow blink
#   error        -> three red flashes, then idle
# State is read from /userdata/xiaozhi-keys/state, written by lamp-handler.sh
# (port 9010) and by keysd.sh (mic mute).
PATH=/usr/bin:/bin:/usr/sbin:/sbin
BASE=/userdata/xiaozhi-keys
LED=/sys/class/leds

setled() { printf '%s' "$2" >"$LED/$1/brightness" 2>/dev/null || true; }
all_off() { setled redled 0; setled greenled 0; setled blueled 0; }
state_now() { cat "$BASE/state" 2>/dev/null || echo idle; }
muted_now() { [ "$(cat "$BASE/mic_muted" 2>/dev/null)" = 1 ]; }

last=""
while :; do
  st=$(state_now)
  muted_now && st=muted
  # LVA briefly emits idle between wake cue end and listening, and between
  # TTS end and continued conversation. Do not flash green for those gaps.
  if [ "$st" = idle ] && [ -n "$last" ] && [ "$last" != idle ]; then
    sleep 0.45
    st2=$(state_now)
    muted_now && st2=muted
    [ "$st2" = idle ] || st=$st2
  fi
  last=$st
  case "$st" in
    idle|off)
      # Standby is plain green solid; blinking is reserved for active states.
      all_off; setled greenled 1; sleep 0.25 ;;
    muted)
      # Mic mute overrides all assistant states: amber = red + green.
      all_off; setled redled 1; setled greenled 1; sleep 0.25 ;;
    wake|wake_word)
      # Instant acknowledgement; the local chime plays at the same time.
      all_off; setled blueled 1; sleep 0.4 ;;
    listening)
      # Microphone is live: even, faster blue blink (50% duty).
      all_off
      while [ "$(state_now)" = listening ] && ! muted_now; do
        setled blueled 1; sleep 0.45
        [ "$(state_now)" = listening ] || break
        setled blueled 0; sleep 0.45
      done ;;
    thinking)
      # Pipeline is thinking: fast blue blink.
      all_off
      while [ "$(state_now)" = thinking ] && ! muted_now; do
        setled blueled 1; sleep 0.12
        setled blueled 0; sleep 0.12
      done ;;
    speaking)
      # Assistant is speaking: steady 1 Hz green blink.
      all_off
      while [ "$(state_now)" = speaking ] && ! muted_now; do
        setled greenled 1; sleep 0.45
        [ "$(state_now)" = speaking ] || break
        setled greenled 0; sleep 0.45
      done ;;
    disconnected)
      # HA link lost: red slow blink until zeroconf reports connected.
      all_off; setled redled 1; sleep 0.12
      all_off; sleep 0.9 ;;
    error)
      # LVA pipeline_error: three red flashes, then return to idle.
      i=0
      while [ "$i" -lt 3 ]; do
        all_off; setled redled 1; sleep 0.15
        all_off; sleep 0.15
        i=$((i + 1))
      done
      echo idle >"$BASE/state" ;;
    *)
      all_off; sleep 0.3 ;;
  esac
done
