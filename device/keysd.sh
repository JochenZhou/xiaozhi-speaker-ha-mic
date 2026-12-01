#!/bin/bash
# Xiaozhi speaker (RK3308) key daemon.
#   KEY_VOLUMEUP(115)   -> raise hardware DAC volume by 2 (0..30), short beep at new level
#   KEY_VOLUMEDOWN(114) -> lower hardware DAC volume by 2, short beep at new level
#   KEY_MICMUTE(248)    -> toggle ADC capture switches (silence up-link, keep stream open)
#   KEY_PLAYPAUSE(164)  -> recognised only, no action
# Reads adc-keys (event1) and gpio-keys (event2) directly; vendor speaker_app is stopped
# while the HA Wyoming satellite owns the audio path.
PATH=/usr/bin:/bin:/usr/sbin:/sbin
BASE=/userdata/xiaozhi-keys
MIC=/userdata/xiaozhi-mic/xiaozhi-mic.sh
FIFO=$BASE/keys.fifo
PIDFILE=$BASE/keysd.pid
mkdir -p "$BASE"
log() { printf '%s %s\n' "$(date '+%F %T')" "$*" >>"$BASE/keysd.log"; }

# The old daemon could die while its event-reader children stayed alive, so a
# plain `ps | grep keysd.sh` in start-keys.sh used to think it was still
# running and never restart the parent. Keep a pid file and only trust a live
# parent process; start-keys.sh uses the same file.
if [ -s "$PIDFILE" ]; then
  old=$(cat "$PIDFILE" 2>/dev/null)
  if [ -n "$old" ] && [ -d "/proc/$old" ] && \
     tr '\0' ' ' <"/proc/$old/cmdline" 2>/dev/null | grep -q "$BASE/keysd.sh"; then
    log "already running pid=$old"
    exit 0
  fi
fi
echo $$ >"$PIDFILE"
trap 'rm -f "$PIDFILE"' EXIT INT TERM

beep() {
  [ -r "$BASE/beep.wav" ] || return 0
  # Use default (softvol) so the reference beep follows Master Playback Volume.
  # plughw:0,0 bypasses softvol and would make the beep level constant.
  if ! timeout 2 aplay -q -D default "$BASE/beep.wav" >/dev/null 2>&1; then
    log "beep playback failed (device busy?)"
  fi
}

vol_now() {
  "$MIC" volume 2>/dev/null | sed -n 's#volume \([0-9][0-9]*\)/30#\1#p' | head -1
}

vol_step() {
  local dir=$1 cur next
  cur=$(vol_now)
  case "$cur" in ''|*[!0-9]*) cur=20 ;; esac
  if [ "$dir" = up ]; then
    next=$((cur + 2)); [ "$next" -gt 30 ] && next=30
  else
    next=$((cur - 2)); [ "$next" -lt 0 ] && next=0
  fi
  "$MIC" volume "$next" >/dev/null 2>&1
  log "volume $cur -> $next"
  beep
}

is_muted() { [ "$(cat "$BASE/mic_muted" 2>/dev/null)" = 1 ]; }

set_mute() {
  local on=$1 g s sw
  for g in 0 1 2 3; do
    for s in Left Right; do
      # ADC MIC Switch is ENUMERATED: 0=Work, 1=Mute.
      if [ "$on" = 1 ]; then sw=1; else sw=0; fi
      if [ "$s" = Right ]; then offset=1; else offset=0; fi
      numid=$((24 + g * 2 + offset))
      amixer -q -c 0 cset numid="$numid" "$sw" >/dev/null 2>&1
    done
  done
  echo "$on" >"$BASE/mic_muted"
  log "mic_mute=$on"
  beep
}

read_dev() {
  local dev=$1 b type code val
  while [ -r "$dev" ]; do
    # struct input_event = 24 bytes: 16-byte timeval, u16 type, u16 code, s32 value
    read -r -a b <<<"$(dd if="$dev" bs=24 count=1 2>/dev/null | od -An -tu1 -v | tr -s ' \n' ' ')"
    if [ ${#b[@]} -ne 24 ]; then sleep 0.2; continue; fi
    type=$(( b[16] | (b[17] << 8) ))
    code=$(( b[18] | (b[19] << 8) ))
    val=$(( b[20] | (b[21] << 8) | (b[22] << 16) | (b[23] << 24) ))
    if [ "$type" = 1 ] && [ "$val" = 1 ]; then
      printf '%s\n' "$code" >"$FIFO"
    fi
  done
}

[ -p "$FIFO" ] || { rm -f "$FIFO"; mkfifo "$FIFO"; }
[ -f "$BASE/mic_muted" ] || echo 0 >"$BASE/mic_muted"
log "keysd started"
read_dev /dev/input/event1 &
read_dev /dev/input/event2 &

exec 3<>"$FIFO"
while read -r code <&3; do
  case "$code" in
    115) vol_step up ;;
    114) vol_step down ;;
    248) if is_muted; then set_mute 0; else set_mute 1; fi ;;
    164) log "playpause pressed (no action)" ;;
    *) log "unmapped key $code" ;;
  esac
done
