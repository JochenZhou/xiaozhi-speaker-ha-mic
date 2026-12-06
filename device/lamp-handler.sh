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
unmute_after_tts() {
  [ -f "$TTSMUTE" ] || return 0
  for n in 24 25 26 27 28 29 30 31; do
    amixer -c 0 cset numid="$n" 0 >/dev/null 2>&1
  done
  rm -f "$TTSMUTE"
}

case "$name" in
  speaking)
    # TTS is played through the speaker with no AEC; the mic would hear it and
    # the wake-word engine could trigger another pipeline. Mute ADC groups for
    # the duration of the speech, unless the user manually muted the mic.
    mute_for_tts
    printf '%s\n' "$name" >"$BASE/state" ;;
  wake)
    # Play the wake chime locally so it is not queued behind the network/Pulse
    # buffer. LVA's own wake sound is a short silence in this setup.
    if [ -r "$BASE/wake.wav" ]; then
      nohup timeout 2 aplay -q -D default "$BASE/wake.wav" >/dev/null 2>&1 &
    fi
    printf 'wake\n' >"$BASE/state" ;;
  idle|listening|thinking|error|disconnected|muted|off)
    unmute_after_tts
    printf '%s\n' "$name" >"$BASE/state" ;;
esac
printf 'HTTP/1.0 200 OK\r\nContent-Type: text/plain\r\nContent-Length: 3\r\n\r\nok\n'
