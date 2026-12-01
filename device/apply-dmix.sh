#!/bin/bash
# Share the speaker DAC between LVA playback and the key beep.
#
# /etc/asound.conf defines pcm.playback as dmix (buffer 4096 frames), but
# LVA used to hold plughw:0,0 exclusively, so keysd's "aplay -D default"
# failed with "device busy". Point LVA at the dmix PCM and give dmix a larger
# buffer so TTS keeps the same jitter margin as the old plughw setup.
set -e
BASE=/userdata/xiaozhi-keys
CONF=/userdata/xiaozhi-mic/config.env
ASOUND=/userdata/.asoundrc

[ -f "$ASOUND" ] || : >"$ASOUND"
if ! grep -q '^pcm\.playback' "$ASOUND"; then
    cat >>"$ASOUND" <<'EOF'

pcm.playback {
    type dmix
    ipc_key 5978293
    ipc_key_add_uid yes
    slave {
        pcm "hw:0,0"
        channels 2
        rate 48000
        period_size 2880
        buffer_size 28800
    }
    bindings { 0 0 1 1 }
}
EOF
fi

if [ -f "$CONF" ]; then
    sed -i 's/^SND_DEVICE=.*/SND_DEVICE=playback/' "$CONF"
fi

echo "dmix configured. Restart the audio service with:"
echo "  /userdata/xiaozhi-mic/xiaozhi-mic.sh restart"
echo "Then verify a key beep while LVA is idle:"
echo "  aplay -q -D default $BASE/beep.wav"
