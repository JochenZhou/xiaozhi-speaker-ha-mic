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
case "$name" in
  idle|listening|thinking|speaking|wake|error|disconnected|muted|off) printf '%s\n' "$name" >"$BASE/state" ;;
esac
printf 'HTTP/1.0 200 OK\r\nContent-Type: text/plain\r\nContent-Length: 3\r\n\r\nok\n'
