#!/usr/bin/env python3
"""Relay PCM from a PulseAudio pipe-sink to the speaker's playback port.

Data is forwarded unchanged: 48 kHz / stereo / S16_LE, which is what the
speaker's device accepts natively.

Two things matter for clean audio:

* The speaker keeps one long-lived ``aplay`` per TCP connection.  If the stream
  goes quiet its ALSA buffer runs dry (XRUN) and the next playback starts with a
  click and a refill stall, so we keep sending: with nothing to play we stream
  silence.
* Flow control is done by the kernel, not in userspace.  A small ``SO_SNDBUF``
  plus a blocking ``sendall`` is exactly the rate the speaker consumes.  The
  earlier userspace pacing let the pipe back up, which stalled PulseAudio's pipe
  sink and made *it* insert silence -- heard as a word being split in two.

PulseAudio writes the pipe in bursts, so a gap of a few tens of milliseconds is
normal; only a longer gap counts as "nothing to play".
"""
import fcntl
import os
import select
import socket
import sys
import time

SPEAKER = os.environ.get("SPEAKER_HOST", "192.168.101.254")
SND_PORT = int(os.environ.get("SPEAKER_SND_PORT", "9001"))
PIPE = os.environ.get("SND_PIPE", "/run/lva/spk.pipe")
BLOCK = int(os.environ.get("SND_BLOCK_BYTES", "8192"))
# Kernel flow-control window: about 0.33 s of 48k/stereo/s16 audio.
SNDBUF = int(os.environ.get("SND_SNDBUF", str(64 * 1024)))
# Grow the kernel FIFO buffer so PulseAudio's writes never block.
PIPE_BYTES = int(os.environ.get("SND_PIPE_BYTES", str(256 * 1024)))
# A gap shorter than this is a normal PulseAudio write burst, not silence.
KEEPALIVE_GAP = float(os.environ.get("SND_KEEPALIVE_GAP", "0.1"))
RETRY_SECONDS = 2.0
REPORT_SECONDS = 10.0


def log(msg):
    sys.stderr.write("spk_bridge: %s\n" % msg)
    sys.stderr.flush()


def connect():
    sock = socket.create_connection((SPEAKER, SND_PORT), timeout=5)
    sock.setsockopt(socket.IPPROTO_TCP, socket.TCP_NODELAY, 1)
    sock.setsockopt(socket.SOL_SOCKET, socket.SO_SNDBUF, SNDBUF)
    sock.settimeout(30)
    return sock


def main():
    while not os.path.exists(PIPE):
        time.sleep(0.2)

    # Non-blocking, so "nothing to play" is distinguishable from "waiting".
    fd = os.open(PIPE, os.O_RDONLY | os.O_NONBLOCK)
    try:
        fcntl.fcntl(fd, fcntl.F_SETPIPE_SZ, PIPE_BYTES)
        log("pipe buffer set to %d bytes" % PIPE_BYTES)
    except OSError as exc:
        log("pipe resize failed: %s" % exc)

    silence = bytes(BLOCK)
    sock = None
    streaming_silence = False
    warned = False
    last_audio_at = time.monotonic()
    report_at = last_audio_at
    pipe_bytes = 0
    log("pipe opened")

    while True:
        if sock is None:
            try:
                sock = connect()
                log("connected to %s:%d" % (SPEAKER, SND_PORT))
                streaming_silence = False
                warned = False
                last_audio_at = time.monotonic()
            except OSError as exc:
                if not warned:
                    log("speaker unavailable: %s (retrying)" % exc)
                    warned = True
                time.sleep(RETRY_SECONDS)
                continue

        ready, _, _ = select.select([fd], [], [], 0.01)
        data = b""
        if ready:
            try:
                data = os.read(fd, BLOCK)
            except BlockingIOError:
                data = b""

        if data:
            pipe_bytes += len(data)
            last_audio_at = time.monotonic()
            if streaming_silence:
                log("audio resume")
                streaming_silence = False
        else:
            if time.monotonic() - last_audio_at < KEEPALIVE_GAP:
                # Short gap: aplay's buffer rides it out; never inject silence
                # into the middle of a sentence.
                continue
            data = silence
            if not streaming_silence:
                log("idle, keeping the stream alive with silence")
                streaming_silence = True
            pipe_bytes = 0
            report_at = time.monotonic()

        try:
            sock.sendall(data)
        except OSError as exc:
            log("send failed: %s" % exc)
            try:
                sock.close()
            except OSError:
                pass
            sock = None
            time.sleep(0.5)
            continue

        now = time.monotonic()
        if pipe_bytes and now - report_at >= REPORT_SECONDS:
            log("real audio %.0f B/s" % (pipe_bytes / (now - report_at)))
            pipe_bytes = 0
            report_at = now


if __name__ == "__main__":
    main()
