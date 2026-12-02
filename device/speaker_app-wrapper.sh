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

if [ ! -f "$MODE" ]; then
  log "wrapper: stock mode"
  cd /oem || exit 1
  LD_LIBRARY_PATH=/userdata/lib:/usr/lib:/oem/lib exec "$BIN" "$@"
fi

rm -f "$VOLFLAG"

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
  # The ALSA Master control is created by the vendor app, sometimes well
  # after WiFi is up.  Set the boot volume here, while the vendor app still
  # owns the mixer; otherwise the speaker can sit at 30/30 for tens of
  # minutes until something else happens to open the control.
  i=0
  while [ "$i" -lt 30 ] && ! amixer -c 0 cget numid=56 >/dev/null 2>&1; do
    sleep 1
    i=$((i + 1))
  done
  if amixer -c 0 cget numid=56 >/dev/null 2>&1; then
    /userdata/xiaozhi-mic/xiaozhi-mic.sh volume "$BOOT_VOLUME" >>"$LOG" 2>&1
    log "wrapper: boot volume $BOOT_VOLUME set before stopping vendor"
    touch "$VOLFLAG"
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

log "wrapper: starting HA bridge"
NO_STOP_SPEAKER=1 /userdata/xiaozhi-mic/xiaozhi-mic.sh start >>"$LOG" 2>&1
log "wrapper: xiaozhi-mic rc=$?"
if [ ! -f "$VOLFLAG" ] && amixer -c 0 cget numid=56 >/dev/null 2>&1; then
  /userdata/xiaozhi-mic/xiaozhi-mic.sh volume "$BOOT_VOLUME" >>"$LOG" 2>&1
  log "wrapper: boot volume $BOOT_VOLUME applied"
  touch "$VOLFLAG"
else
  log "wrapper: master volume not ready; will retry from watchdog"
fi
/userdata/xiaozhi-keys/start-keys.sh >>"$LOG" 2>&1
log "wrapper: start-keys rc=$?"

# Keep the supervisor from restarting us, and re-check the key/LED daemons:
# on this box keysd can die while the wrapper survives, which makes the
# physical buttons silently stop working.
while :; do
  sleep 15
  /userdata/xiaozhi-keys/start-keys.sh >/dev/null 2>&1
  if [ ! -f "$VOLFLAG" ] && amixer -c 0 cget numid=56 >/dev/null 2>&1; then
    /userdata/xiaozhi-mic/xiaozhi-mic.sh volume "$BOOT_VOLUME" >/dev/null 2>&1
    log "wrapper: boot volume $BOOT_VOLUME applied (retry)"
    touch "$VOLFLAG"
  fi
done
