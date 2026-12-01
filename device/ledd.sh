#!/bin/bash
# Xiaozhi speaker LED renderer.
#   idle                      -> green solid
#   listening (wake/聆听)      -> blue solid
#   thinking (思考)            -> blue blink
#   speaking (播报)            -> green blink
#   mic muted                 -> red solid (overrides everything)
# State is read from /userdata/xiaozhi-keys/state, written by lamp-handler.sh (port 9010)
# and by keysd.sh (mic mute).
PATH=/usr/bin:/bin:/usr/sbin:/sbin
BASE=/userdata/xiaozhi-keys
LED=/sys/class/leds
ON=200

setled() { printf '%s' "$2" >"$LED/$1/brightness" 2>/dev/null || true; }
all_off() { setled redled 0; setled greenled 0; setled blueled 0; }
state_now() { cat "$BASE/state" 2>/dev/null || echo idle; }

# Ease-in/ease-out brightness table; LED brightness is not linear to the eye.
BREATH="0 0 1 2 4 8 16 28 44 64 88 116 148 180 210 234 250 255 255 250 234 210 180 148 116 88 64 44 28 16 8 4 2 1 0"
breathe() {
  # $1 = led, $2 = step seconds, $3 = state that keeps it running,
  # $4 = optional brightness cap (default 255)
  cap=${4:-255}
  while [ "$(state_now)" = "$3" ]; do
    for b in $BREATH; do
      [ "$(state_now)" = "$3" ] || return 0
      setled "$1" $((b * cap / 255))
      sleep "$2"
    done
  done
}

last=""
while :; do
  st=$(state_now)
  [ "$(cat "$BASE/mic_muted" 2>/dev/null)" = 1 ] && st=muted || true
  # LVA briefly emits idle between wake cue end and listening, and between
  # TTS end and continued conversation. Do not flash green for those gaps.
  if [ "$st" = idle ] && [ -n "$last" ] && [ "$last" != idle ]; then
    sleep 0.45
    st2=$(state_now)
    [ "$(cat "$BASE/mic_muted" 2>/dev/null)" = 1 ] && st2=muted || true
    [ "$st2" = idle ] || st=$st2
  fi
  last=$st
  case "$st" in
    idle|off)
      # Slow, dim green breathing = standby. Brightness is capped so it is
      # visible in the dark without competing with speech.
      all_off; breathe greenled 0.12 idle 64 ;;
    muted)
      # Mic mute overrides all assistant states: amber = red + green.
      all_off; setled redled 255; setled greenled 72; sleep 0.25 ;;
    wake|wake_word)
      # Instant acknowledgement: solid blue, then listening breathes.
      all_off; setled blueled $ON; sleep 0.1 ;;
    listening)
      # Slow blue breathing = microphone is live.
      all_off; breathe blueled 0.09 listening ;;
    disconnected)
      # HA link lost: red twinkle until zeroconf reports connected.
      all_off; setled redled 255; sleep 0.12
      all_off; sleep 0.35 ;;
    error)
      # LVA pipeline_error: three red flashes, then return to idle.
      i=0
      while [ "$i" -lt 3 ]; do
        all_off; setled redled 255; sleep 0.15
        all_off; sleep 0.15
        i=$((i + 1))
      done
      echo idle >"$BASE/state" ;;
    thinking)
      # Fast blue blink while the pipeline is thinking.
      all_off
      while [ "$(state_now)" = thinking ]; do
        setled blueled $ON; sleep 0.12
        setled blueled 0;   sleep 0.12
      done ;;
    speaking)
      # Green breathing while TTS is speaking.
      all_off; breathe greenled 0.08 speaking ;;
    *)
      all_off; sleep 0.3 ;;
  esac
done
