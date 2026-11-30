#!/bin/sh
# Install Linux Voice Assistant + PulseAudio bridge for the Xiaozhi speaker
# on a plain Debian/Ubuntu host (tested on Debian 12).
#
#   ./install-lva.sh                 install and start
#   SPEAKER_HOST=192.168.101.254 ./install-lva.sh
#
# Everything lives in /opt/lva. Re-running is safe.
set -e

BASE=${BASE:-/opt/lva}
SPEAKER_HOST=${SPEAKER_HOST:-192.168.101.254}
MIC_PORT=${MIC_PORT:-9000}
SND_PORT=${SND_PORT:-9001}
NAME=${NAME:-xiaozhi-lva}
PORT=${PORT:-6053}
SRC_DIR=${SRC_DIR:-$BASE/src}
PIP_INDEX=${PIP_INDEX:-https://pypi.tuna.tsinghua.edu.cn/simple}
TARBALL_URL=${TARBALL_URL:-https://gh-proxy.com/https://github.com/OHF-Voice/linux-voice-assistant/archive/refs/heads/main.tar.gz}

HERE=$(cd "$(dirname "$0")" && pwd)

if [ "$(id -u)" != "0" ]; then
    echo "error: run as root" >&2
    exit 1
fi

echo "==> installing system packages"
DEBIAN_FRONTEND=noninteractive apt-get update -qq
DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends \
    pulseaudio libpulse0 libasound2 libmpv2 ffmpeg curl ca-certificates \
    python3-venv python3-pip >/dev/null

echo "==> fetching Linux Voice Assistant"
mkdir -p "$BASE"
if [ ! -d "$SRC_DIR/linux_voice_assistant" ]; then
    tmp=$(mktemp -d)
    curl -fsSL -o "$tmp/lva.tar.gz" "$TARBALL_URL"
    tar xzf "$tmp/lva.tar.gz" -C "$tmp"
    rm -rf "$SRC_DIR"
    mv "$tmp"/linux-voice-assistant-* "$SRC_DIR"
    rm -rf "$tmp"
fi

echo "==> creating virtualenv"
[ -d "$BASE/venv" ] || python3 -m venv "$BASE/venv"
SETUPTOOLS_SCM_PRETEND_VERSION=1.0.0 \
    "$BASE/venv/bin/pip" install -q --no-cache-dir -i "$PIP_INDEX" "$SRC_DIR"

echo "==> installing wake words and sounds"
SITE=$("$BASE/venv/bin/python" -c 'import site; print(site.getsitepackages()[0])')
mkdir -p "$SITE/wakewords" "$SITE/sounds"
cp -a "$SRC_DIR/wakewords/." "$SITE/wakewords/"
cp -a "$SRC_DIR/sounds/." "$SITE/sounds/"

echo "==> installing scripts"
cp "$HERE/mic_bridge.py" "$HERE/spk_bridge.py" "$HERE/start-lva.sh" "$BASE/"
chmod +x "$BASE/start-lva.sh"

mkdir -p "$BASE/data" "$BASE/logs"

cat >/etc/systemd/system/lva-xiaozhi.service <<EOF
[Unit]
Description=Linux Voice Assistant (Xiaozhi speaker TCP audio bridge)
After=network-online.target
Wants=network-online.target

[Service]
Type=simple
WorkingDirectory=$BASE
Environment=SPEAKER_HOST=$SPEAKER_HOST
Environment=SPEAKER_MIC_PORT=$MIC_PORT
Environment=SPEAKER_SND_PORT=$SND_PORT
Environment=PULSE_SERVER=unix:/run/lva/pulse.sock
ExecStart=$BASE/start-lva.sh --name $NAME --audio-input-device "Unix FIFO source /run/lva/mic.pipe" --audio-output-device pulse/xiaozhi_out --wake-model okay_nabu --port $PORT --preferences-file $BASE/data/preferences.json --enable-sendspin-bridge 0
Restart=always
RestartSec=5
KillMode=control-group

[Install]
WantedBy=multi-user.target
EOF

systemctl daemon-reload
systemctl enable lva-xiaozhi.service >/dev/null 2>&1 || true
systemctl restart lva-xiaozhi.service

sleep 6
systemctl is-active lva-xiaozhi.service
echo
echo "LVA should now be discoverable in Home Assistant (ESPHome, port $PORT)."
echo "Add it manually if mDNS does not reach HA: host 0.0.0.0 with port $PORT."
