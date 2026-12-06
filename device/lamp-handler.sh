#!/bin/bash
# inetd handler for TCP 9010: accepts "GET /state?name=thinking ..." or a bare state word.
PATH=/usr/bin:/bin:/usr/sbin:/sbin
BASE=/userdata/xiaozhi-keys
IFS= read -r -t 3 line || true
name=""
case "$line" in
  *name=*) name=$(printf '%s' "$line" | sed -n 's/.*name=\([a-zA-Z_-]*\).*/\1/p') ;;
  *)       name=$(printf '%s' "$line" | tr -d '\r' | awk '{print $1}') ;;
esac
TTSMUTE=$BASE/.tts-mic-muted
mute_for_tts() {
  [ "$(cat "$BASE/mic_muted" 2>/dev/null)" = "1" ] && return 0
  for n in 24 25 26 27 28 29 30 31; do
    amixer -c 0 cset numid="$n" 1 >/dev/null 2>&1
  done
  : >"$TTSMUTE"
}
log_state() {
  printf '%s %s\n' "$(date '+%F %T')" "$name" >>"$BASE/led-state.log" 2>/dev/null || true
}
unmute_now() {
  [ -f "$TTSMUTE" ] || return 0
  for n in 24 25 26 27 28 29 30 31; do
    amixer -c 0 cset numid="$n" 0 >/dev/null 2>&1
  done
  rm -f "$TTSMUTE"
  printf '%s unmuted\n' "$(date '+%F %T')" >>"$BASE/led-state.log" 2>/dev/null || true
}
unmute_delayed() {
  [ -f "$TTSMUTE" ] || return 0
  BASE="$BASE" TTSMUTE="$TTSMUTE" nohup sh -c '
    sleep 2
    [ -f "$TTSMUTE" ] || exit 0
    [ "$(cat "$BASE/state" 2>/dev/null)" = idle ] || exit 0
    for n in 24 25 26 27 28 29 30 31; do
      amixer -c 0 cset numid="$n" 0 >/dev/null 2>&1
    done
    rm -f "$TTSMUTE"
    printf "%s delayed-unmuted\n" "$(date +%F\ %T)" >>"$BASE/led-state.log"
  ' >/dev/null 2>&1 &
}

case "$name" in
  speaking)
    # TTS is played through the speaker with no AEC; the mic would hear it and
    # the wake-word engine could trigger another pipeline. Mute ADC groups for
    # the duration of the speech, unless the user manually muted the mic.
    log_state
    mute_for_tts
    printf '%s muted-for-tts\n' "$(date '+%F %T')" >>"$BASE/led-state.log" 2>/dev/null || true
    printf '%s\n' "$name" >"$BASE/state" ;;
  wake)
    log_state
    # Play the wake chime locally so it is not queued behind the network/Pulse
    # buffer. LVA's own wake sound is a short silence in this setup.
    if [ -r "$BASE/wake.wav" ]; then
      nohup timeout 2 aplay -q -D default "$BASE/wake.wav" >/dev/null 2>&1 &
    fi
    printf 'wake\n' >"$BASE/state" ;;
  idle)
    log_state
    # AudioStop is sent as soon as the last TTS chunk leaves HA, not when the
    # speaker finishes playing it. Keep the mic muted for 2 more seconds.
    unmute_delayed
    printf '%s\n' "$name" >"$BASE/state" ;;
  listening|thinking|error|disconnected|muted|off)
    log_state
    unmute_now
    printf '%s\n' "$name" >"$BASE/state" ;;
esac
printf 'HTTP/1.0 200 OK\r\nContent-Type: text/plain\r\nContent-Length: 3\r\n\r\nok\n'
