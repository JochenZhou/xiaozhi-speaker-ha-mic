#!/bin/sh
# Boot wrapper for the Glodon speaker.
#
# Rootfs is a read-only squashfs, so this wrapper is installed as
# /oem/bin/speaker_app (the only boot hook S99speaker.sh runs). The original
# vendor binary is kept at /userdata/speaker_app.bin.
#
#   touch /userdata/xiaozhi-keys/ha-mode   -> HA mic/speaker bridge mode
#   rm    /userdata/xiaozhi-keys/ha-mode   -> stock speaker_app mode
#
# The vendor app must run first: it is what brings up WiFi on this box. Once
# the network is up, stop it and hand the audio card to the HA bridge. If
# stopping it drops the network, restart it and stay in stock mode rather than
# leaving the device unreachable.
BASE=/userdata/xiaozhi-keys
BIN=/userdata/speaker_app.bin
MODE=$BASE/ha-mode
LOG=$BASE/boot.log
BOOT_VOLUME=${BOOT_VOLUME:-10}
VOLFLAG=$BASE/.boot-volume-applied
VOLUNTIL=$BASE/.boot-volume-until
PATH=/sbin:/usr/sbin:/bin:/usr/bin
log() { printf '%s %s\n' "$(date '+%F %T')" "$*" >>"$LOG"; }

network_up() {
  ip route 2>/dev/null | grep -q '^default' || return 1
  ip -4 addr show wlan0 2>/dev/null | grep -q 'inet '
}

start_vendor() {
  cd /oem || return 1
  LD_LIBRARY_PATH=/userdata/lib:/usr/lib:/oem/lib "$BIN" >>"$LOG" 2>&1 &
  vendor_pid=$!
}

stop_vendor() {
  [ -n "$vendor_pid" ] || return 0
  kill -TERM "$vendor_pid" 2>/dev/null
  i=0
  while [ "$i" -lt 20 ] && kill -0 "$vendor_pid" 2>/dev/null; do
    sleep 0.2
    i=$((i + 1))
  done
  kill -9 "$vendor_pid" 2>/dev/null
  wait "$vendor_pid" 2>/dev/null
  vendor_pid=""
}

# "Master Playback Volume" is an ALSA softvol control from /etc/asound.conf;
# it only appears when something opens the default PCM. Create it ourselves
# with 100 ms of silence so the boot volume can be set immediately instead of
# waiting for a key beep or the add-on to open the mixer (which previously
# left the speaker at 30/30 for tens of minutes).
ensure_master() {
  if ! amixer -c 0 cget numid=56 >/dev/null 2>&1; then
    log "wrapper: creating softvol Master with 100ms silence"
    dd if=/dev/zero bs=19200 count=1 2>/dev/null |
      aplay -D default -f S16_LE -r 48000 -c 2 -t raw -q >/dev/null 2>&1
  fi
  amixer -c 0 cget numid=56 >/dev/null 2>&1
}

set_boot_volume() {
  ensure_master || return 1
  /userdata/xiaozhi-mic/xiaozhi-mic.sh volume "$BOOT_VOLUME" >/dev/null 2>&1
}

if [ ! -f "$MODE" ]; then
  log "wrapper: stock mode"
  cd /oem || exit 1
  LD_LIBRARY_PATH=/userdata/lib:/usr/lib:/oem/lib exec "$BIN" "$@"
fi

rm -f "$VOLFLAG" "$VOLUNTIL"

if ! network_up; then
  log "wrapper: bringing up vendor app for WiFi"
  start_vendor
  i=0
  while [ "$i" -lt 90 ]; do
    network_up && break
    sleep 1
    i=$((i + 1))
  done
  if ! network_up; then
    log "wrapper: no network after 90s; keeping vendor app"
    while :; do sleep 60; done
  fi
  log "wrapper: network up; stopping vendor app"
  stop_vendor
  sleep 3
  if ! network_up; then
    log "wrapper: network dropped after vendor stop; restoring vendor app"
    start_vendor
    while :; do sleep 60; done
  fi
else
  log "wrapper: network already up; skipping vendor app"
fi

if [ -f "$BASE/wyoming-mode" ]; then
  log "wrapper: starting Wyoming bridge"
  killall inetd 2>/dev/null
  killall arecord 2>/dev/null
  killall aplay 2>/dev/null
  /usr/sbin/inetd /userdata/ha-mic.conf >>"$LOG" 2>&1
  log "wrapper: wyoming inetd rc=$?"
else
  log "wrapper: starting HA bridge"
  NO_STOP_SPEAKER=1 /userdata/xiaozhi-mic/xiaozhi-mic.sh start >>"$LOG" 2>&1
  log "wrapper: xiaozhi-mic rc=$?"
fi
if set_boot_volume; then
  touch "$VOLFLAG"
  printf '%s\n' "$(( $(date +%s) + 90 ))" >"$VOLUNTIL"
  log "wrapper: boot volume $BOOT_VOLUME applied"
else
  log "wrapper: master volume not ready; will retry from watchdog"
fi
/userdata/xiaozhi-keys/start-keys.sh >>"$LOG" 2>&1
log "wrapper: start-keys rc=$?"

# Keep the supervisor from restarting us, re-check the key/LED daemons, and
# keep re-applying the boot volume for 90 s: LVA restores its saved volume
# during the first handshake, which would otherwise reset the speaker to
# 30/30 shortly after boot.
while :; do
  sleep 15
  /userdata/xiaozhi-keys/start-keys.sh >/dev/null 2>&1
  now=$(date +%s 2>/dev/null)
  until=$(cat "$VOLUNTIL" 2>/dev/null)
  case "$now:$until" in
    *[!0-9:]*) ;;
    *)
      if [ -n "$now" ] && [ -n "$until" ] && [ "$now" -lt "$until" ]; then
        set_boot_volume >/dev/null 2>&1 || true
      elif [ ! -f "$VOLFLAG" ] && set_boot_volume; then
        touch "$VOLFLAG"
        printf '%s\n' "$(( ${now:-0} + 90 ))" >"$VOLUNTIL"
        log "wrapper: boot volume $BOOT_VOLUME applied (retry)"
      fi
      ;;
  esac
done
