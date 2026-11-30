#!/bin/sh
# Install xiaozhi-mic on a Glodon Xiaozhi speaker (RK3308 / Buildroot).
#
#   ./install.sh            install only
#   ./install.sh --start    install and take the microphone right away
#   ./install.sh --uninstall
#
# Everything lives in /userdata/xiaozhi-mic; the read-only root filesystem
# is never touched.

set -e

BASE_DIR=${BASE_DIR:-/userdata/xiaozhi-mic}
SRC_DIR=$(cd "$(dirname "$0")" && pwd)
START=0
UNINSTALL=0

for arg in "$@"; do
    case "$arg" in
        --start) START=1 ;;
        --uninstall) UNINSTALL=1 ;;
        -h|--help)
            cat <<'USAGE'
xiaozhi-mic installer

  ./install.sh               install into /userdata/xiaozhi-mic
  ./install.sh --start       install and take the microphone now
  ./install.sh --uninstall   stop serving and remove /userdata/xiaozhi-mic
USAGE
            exit 0
            ;;
        *) echo "unknown option: $arg" >&2; exit 1 ;;
    esac
done

if [ "$(id -u)" != "0" ]; then
    echo "error: run as root" >&2
    exit 1
fi

if [ "$UNINSTALL" = "1" ]; then
    if [ -x "$BASE_DIR/xiaozhi-mic.sh" ]; then
        "$BASE_DIR/xiaozhi-mic.sh" stop || true
    fi
    rm -rf "$BASE_DIR"
    echo "removed $BASE_DIR"
    exit 0
fi

for t in /usr/bin/arecord /usr/bin/aplay /usr/sbin/inetd; do
    [ -x "$t" ] || { echo "error: $t not found - unsupported firmware?" >&2; exit 1; }
done

mkdir -p "$BASE_DIR"

RAW_BASE=${RAW_BASE:-https://raw.githubusercontent.com/JochenZhou/xiaozhi-speaker-ha-mic/main}
if [ -f "$SRC_DIR/xiaozhi-mic.sh" ]; then
    SRC=$SRC_DIR/xiaozhi-mic.sh
else
    # Running from a pipe (wget -O- ... | sh), fetch the engine
    SRC=/tmp/xiaozhi-mic.sh
    if ! wget -q -O "$SRC" "$RAW_BASE/xiaozhi-mic.sh"; then
        echo "error: xiaozhi-mic.sh not found next to install.sh, and download failed" >&2
        exit 1
    fi
fi
cp "$SRC" "$BASE_DIR/xiaozhi-mic.sh"
chmod 755 "$BASE_DIR/xiaozhi-mic.sh"

if [ ! -f "$BASE_DIR/config.env" ]; then
    cat >"$BASE_DIR/config.env" <<'EOF'
# xiaozhi-mic configuration. Uncomment and edit, then restart the service.
#MIC_PORT=9000
#SND_PORT=9001
#MIC_RATE=16000
#MIC_CHANNELS=8
#MIC_DEVICE=hw:0,0
#SND_RATE=22050
#SND_CHANNELS=1
#SND_DEVICE=default
EOF
    echo "wrote default $BASE_DIR/config.env"
fi

echo "installed: $BASE_DIR/xiaozhi-mic.sh"

if [ "$START" = "1" ]; then
    "$BASE_DIR/xiaozhi-mic.sh" start
else
    cat <<EOF

Next steps:
  $BASE_DIR/xiaozhi-mic.sh start     # take the mic, serve :9000 / :9001
  $BASE_DIR/xiaozhi-mic.sh status
  $BASE_DIR/xiaozhi-mic.sh stop      # restore the stock speaker app

Optional shell alias:
  alias xiaozhi-mic=$BASE_DIR/xiaozhi-mic.sh
EOF
fi
